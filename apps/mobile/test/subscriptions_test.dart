// All payees, amounts and dates in this file are synthetic.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/insights.dart';
import 'package:money_app/app/jobs/entries.dart';
import 'package:money_app/app/jobs/job_runner.dart';
import 'package:money_app/app/jobs/saved_insights.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/links.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/route_opener.dart';
import 'package:money_app/app/routes.dart';
import 'package:money_app/app/shell.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/subscriptions.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/features/overview/overview_page.dart';
import 'package:money_app/features/subscriptions/subscriptions_page.dart';
import 'package:money_app/preview/sample_source.dart';

SavedRecurrence rec(
  String name,
  int amount, {
  DateTime? next,
  Cadence cadence = Cadence.monthly,
  bool subscription = true,
  bool lapsed = false,
  bool mandate = false,
  int? previous,
  DateTime? changedAt,
  MoneyFlow flow = MoneyFlow.spend,
  String? lastId,
}) {
  final at = next ?? DateTime(2026, 12, 5, 9);
  return SavedRecurrence(
    payeeKey: name.toLowerCase(),
    payee: name,
    category: 'subscriptions',
    flow: flow,
    cadence: cadence,
    currentMinor: amount,
    previousMinor: previous,
    lastMinor: amount,
    lastAt: DateTime(at.year, at.month - 1, at.day, at.hour),
    lastId: lastId,
    nextAt: at,
    priceChanged: previous != null,
    priceChangedAt: changedAt,
    spreadPercent: 0,
    mandate: mandate,
    lapsed: lapsed,
    confidence: 100,
    count: 4,
    subscription: subscription,
  );
}

PayeeRef ref(String name) => PayeeRef.named(name, credit: false)!;

MoneySnapshot snap({
  List<SavedRecurrence> recurrences = const [],
  List<UpcomingCharge> upcoming = const [],
  Map<PayeeRef, PayeeChoices> choices = const {},
  DateTime? asOf,
  bool saved = true,
}) => MoneySnapshot(
  month: DateTime(2026, 12),
  spentMinor: 0,
  spentLastMonthMinor: null,
  incomeMinor: 0,
  dailySpendMinor: const [0, 0, 0],
  upcoming: upcoming,
  coverage: null,
  people: const [],
  txns: const [],
  review: const [],
  recurrences: recurrences,
  payeeChoices: choices,
  recurrencesSaved: saved,
  asOf: asOf ?? DateTime(2026, 12, 3, 20),
);

void main() {
  group('which are subscriptions', () {
    test('only those insights calls one, money out, not marked by the user; stopped apart', () {
      final s = subscriptionsOf(
        [
          rec('Streamco', 64900, next: DateTime(2026, 12, 9)),
          rec('Musicbox', 11900, next: DateTime(2026, 12, 5)),
          rec('Fund house', 500000, subscription: false),
          rec('Employer', 100, flow: MoneyFlow.income),
          rec('Gym', 99900, lapsed: true, next: DateTime(2026, 9, 3)),
          rec('Old club', 50000, lapsed: true, next: DateTime(2026, 6, 3)),
          rec('Newsdaily', 9900),
        ],
        {
          ref('Newsdaily'): PayeeChoices(notSubscriptionAt: DateTime(2026, 12, 1)),
          ref('Musicbox'): const PayeeChoices(displayName: 'My music'),
        },
      );
      expect(s.live.map((x) => x.title), ['My music', 'Streamco'], reason: 'soonest first; the name the user gave');
      expect(s.live.first.payee, ref('Musicbox'), reason: 'keyed by the derived name, never the given one');
      expect(s.stopped.map((x) => x.title), ['Gym', 'Old club'], reason: 'most recently paid first');
      expect(s.hidden.map((x) => x.title), ['Newsdaily'], reason: 'marked: listed apart, to show again');
      expect(s.monthlyMinor, 64900 + 11900);
    });

    test('a price rise shows for a while after it, not only with its first payment', () {
      final r = rec('Streamco', 69900, previous: 64900, changedAt: DateTime(2026, 11, 6, 9));
      final settled = SavedRecurrence.fromJson({...r.toJson(), 'changed': false})!;
      expect(settled.priceRoseAsOf(DateTime(2026, 12, 3)), isTrue, reason: '27 days after');
      expect(settled.priceRoseAsOf(DateTime(2026, 12, 12)), isFalse, reason: '36 days after');
      expect(r.priceRoseAsOf(DateTime(2027, 3, 1)), isTrue, reason: 'still the newest payment');
      final down = rec('Cheaper', 39900, previous: 49900, changedAt: DateTime(2026, 12, 1));
      expect(down.priceRoseAsOf(DateTime(2026, 12, 3)), isFalse);
    });

    test('the monthly figure is insights\' exact sum over the live ones', () {
      final s = subscriptionsOf([
        rec('Streamco', 64900),
        rec('Cloudbox', 149900, cadence: Cadence.yearly, next: DateTime(2027, 2, 1)),
        rec('Insureco', 29900, cadence: Cadence.quarterly, next: DateTime(2027, 1, 1)),
        rec('Gym', 99900, lapsed: true),
      ], const {});
      // (64900 * 12 + 149900 + 29900 * 4) / 12 = 87358.33 → 87358.
      expect(s.monthlyMinor, 87358);
      expect(
        s.monthlyMinor,
        monthlyEquivalentMinor([(Cadence.monthly, 64900), (Cadence.yearly, 149900), (Cadence.quarterly, 29900)]),
      );
    });

    test('the snapshot computes them once', () {
      final data = snap(recurrences: [rec('Streamco', 64900)]);
      expect(identical(data.subscriptions, data.subscriptions), isTrue);
    });
  });

  group('Upcoming', () {
    test('renewals by their expected date within two weeks, then the reminders not already shown', () {
      final data = snap(
        recurrences: [
          rec('Streamco', 64900, next: DateTime(2026, 12, 6, 9), mandate: true),
          rec('Musicbox', 11900, next: DateTime(2026, 12, 3, 23)),
          rec('Late', 5000, next: DateTime(2026, 12, 2, 9)),
          rec('Far', 7000, next: DateTime(2026, 12, 18, 9)),
          rec('Edge', 8000, next: DateTime(2026, 12, 17, 9)),
          rec('Gym', 99900, lapsed: true, next: DateTime(2026, 12, 4)),
        ],
        upcoming: [
          UpcomingCharge(title: 'streamco', amountMinor: 64900, noticed: DateTime(2026, 12, 2), via: 'My Bank'),
          UpcomingCharge(title: 'Card bill', amountMinor: 900000, noticed: DateTime(2026, 12, 1), via: 'Card'),
        ],
      );
      final u = upcomingOf(data);
      expect(u.map((x) => x.title), ['Musicbox', 'Streamco', 'Edge', 'Card bill']);
      expect(u[1].due, DateTime(2026, 12, 6, 9));
      expect(u[1].via, 'AutoPay');
      expect(u[0].via, 'Monthly');
      expect(u.last.due, isNull);
    });

    test('a renamed payee\'s reminder is still the renewal (same payee key)', () {
      final data = snap(
        recurrences: [rec('Streamco', 64900, next: DateTime(2026, 12, 6, 9))],
        choices: {ref('Streamco'): const PayeeChoices(displayName: 'Movies')},
        upcoming: [
          UpcomingCharge(
            title: 'Streamco',
            amountMinor: 64900,
            noticed: DateTime(2026, 12, 2),
            via: 'My Bank',
            payeeKey: ref('Streamco').key,
          ),
          UpcomingCharge(
            title: 'Movies',
            amountMinor: 1000,
            noticed: DateTime(2026, 12, 2),
            via: 'My Bank',
            payeeKey: ref('Movies hall').key,
          ),
        ],
      );
      expect(upcomingOf(data).map((x) => (x.title, x.amountMinor)), [('Movies', 64900), ('Movies', 1000)]);
    });

    test('day words count calendar days', () {
      final now = DateTime(2026, 12, 3, 23, 30);
      expect(relativeDay(DateTime(2026, 12, 3, 1), now), 'today');
      expect(relativeDay(DateTime(2026, 12, 4, 0, 10), now), 'tomorrow');
      expect(relativeDay(DateTime(2026, 12, 6), now), 'in 3 days');
      expect(relativeDay(DateTime(2026, 12, 2), now), 'yesterday');
      expect(relativeDay(DateTime(2026, 11, 30), now), '3 days ago');
      expect(relativeDay(DateTime(2027, 1, 1), now), 'in 29 days');
    });

    testWidgets('the Overview tiles say when each is due; "See all" opens Subscriptions', (t) async {
      t.view.physicalSize = const Size(412 * 2, 1600 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      var opened = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: OverviewPage(
              data: snap(
                recurrences: [rec('Streamco', 64900, next: DateTime(2026, 12, 6, 9), mandate: true)],
                upcoming: [
                  UpcomingCharge(title: 'Card bill', amountMinor: 900000, noticed: DateTime(2026, 12, 1), via: 'Card'),
                ],
              ),
              onSubscriptions: () => opened++,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Due 6 Dec'), findsOneWidget);
      expect(find.text('In 3 days · AutoPay'), findsOneWidget);
      expect(find.text('Seen 1 Dec'), findsOneWidget, reason: 'a reminder without a due date');
      await t.tap(find.text('Streamco'));
      await t.tap(find.byKey(const ValueKey('upcoming-see-all')));
      expect(opened, 2);
      await t.tap(find.text('Card bill'));
      expect(opened, 2, reason: 'a reminder is not a subscription');
    });
  });

  group('heads-ups', () {
    final morning = DateTime(2026, 12, 3, 9);

    test('one per renewal due in two days (or tomorrow), with its price, opening Subscriptions', () {
      final ns = renewalNudges(
        [
          rec('Streamco', 64900, next: DateTime(2026, 12, 5, 6), mandate: true),
          rec('Musicbox', 11900, next: DateTime(2026, 12, 4, 21)),
          rec('Today', 5000, next: DateTime(2026, 12, 3, 22)),
          rec('Later', 7000, next: DateTime(2026, 12, 6, 6)),
          rec('Gym', 99900, next: DateTime(2026, 12, 5), lapsed: true),
          rec('Fund', 500000, next: DateTime(2026, 12, 5), subscription: false),
          rec('Hidden', 9900, next: DateTime(2026, 12, 5, 7)),
        ],
        {ref('Hidden'): PayeeChoices(notSubscriptionAt: DateTime(2026, 11, 1))},
        morning: morning,
        now: morning,
      );
      expect(ns.map((n) => n.title), ['Musicbox renews tomorrow · ₹119', 'Streamco renews in 2 days · ₹649']);
      final n = ns.last;
      expect(n.kind, NudgeKind.renewal);
      expect(n.body, 'Monthly · AutoPay · due 5 Dec');
      expect(n.dedupeKey, 'renewal:streamco:2026-12-05');
      expect(n.coveredBy, ['renewal:day:2026-12-05']);
      expect(n.route, const SubscriptionsRoute());
      expect(NudgeKind.renewal.lockScreen, 'A subscription update');
    });

    test('several due the same day are one', () {
      final ns = renewalNudges(
        [
          rec('Streamco', 64900, next: DateTime(2026, 12, 5, 6)),
          rec('Musicbox', 11900, next: DateTime(2026, 12, 5, 9)),
          rec('Newsdaily', 49950, next: DateTime(2026, 12, 5, 21)),
        ],
        const {},
        morning: morning,
        now: morning,
      );
      final n = ns.single;
      expect(n.title, '3 renewals in 2 days · ₹1,267.50');
      expect(n.body, 'Streamco ₹649 · Musicbox ₹119 · Newsdaily ₹499.50');
      expect(n.dedupeKey, 'renewal:day:2026-12-05');
    });

    test('a price that went up is told once, within a week of the payment', () {
      final up = rec(
        'Streamco',
        64900,
        previous: 49900,
        changedAt: DateTime(2026, 11, 28, 9),
        next: DateTime(2026, 12, 28, 9),
      );
      final ns = renewalNudges([up], const {}, morning: morning, now: morning);
      expect(ns.single.title, 'Streamco went up to ₹649');
      // F4f M6: its newest payment only on a statement: quiet.
      expect(renewalNudges([up], const {}, morning: morning, now: morning, quietPrice: (_) => true), isEmpty);
      expect(ns.single.body, 'From ₹499 a month, since 28 Nov.');
      expect(ns.single.dedupeKey, 'price:streamco:64900');
      expect(
        renewalNudges([up], const {}, morning: DateTime(2026, 12, 6, 9), now: DateTime(2026, 12, 6, 9)),
        isEmpty,
        reason: 'more than a week after',
      );
      final down = rec(
        'Cheaper',
        39900,
        previous: 49900,
        changedAt: DateTime(2026, 12, 1),
        next: DateTime(2026, 12, 31),
      );
      expect(
        renewalNudges([down], const {}, morning: morning, now: morning),
        isEmpty,
        reason: 'only a rise',
      );
    });

    test('a step beyond twice is told when its second payment confirms it', () {
      // lastAt is a month before next: 1 Dec; the change began a month earlier.
      final big = rec(
        'Tvbox',
        49900,
        previous: 19900,
        changedAt: DateTime(2026, 11, 1, 9),
        next: DateTime(2027, 1, 1, 9),
      );
      final ns = renewalNudges([big], const {}, morning: morning, now: morning);
      expect(ns.single.title, 'Tvbox went up to ₹499');
      expect(ns.single.body, 'From ₹199 a month, since 1 Nov.');
    });
  });

  group('the reminders job', () {
    late MemoryKeyValueStore kv;
    late Prefs prefs;
    late MemoryNudgeNotifier notifier;
    late DateTime clock;

    setUp(() {
      kv = MemoryKeyValueStore();
      prefs = Prefs(kv);
      notifier = MemoryNudgeNotifier();
    });

    Future<JobRun?> run(
      DateTime now,
      List<SavedRecurrence> rs, {
      Map<PayeeRef, PayeeChoices> choices = const {},
    }) async {
      clock = now;
      final center = NudgeCenter(prefs: prefs, store: kv, notifier: notifier, now: () => clock);
      return JobRunner(log: JobLog(kv), nudges: center).run(
        const RemindersEntry(),
        JobContext(
          now: now,
          prefs: await prefs.readAll(),
          insights: SavedInsights(computedAt: now, recurrences: rs),
          payeeChoices: choices,
        ),
      );
    }

    final subs = [
      rec('Streamco', 64900, next: DateTime(2026, 12, 5, 6)),
      rec('Musicbox', 11900, next: DateTime(2026, 12, 5, 9)),
      rec('Newsdaily', 9900, next: DateTime(2026, 12, 6, 9)),
    ];

    test('posts each once: a group told on one morning is not told again alone', () async {
      await run(DateTime(2026, 12, 3, 9), subs);
      expect(notifier.shown.map((n) => n.title), ['2 renewals in 2 days · ₹768']);
      expect(notifier.shown.single.lockScreen, 'A subscription update');
      expect(notifier.shown.single.route, 'money://subscriptions');
      // The same morning again (WorkManager retried): nothing new.
      await run(DateTime(2026, 12, 3, 11), subs);
      expect(notifier.shown, hasLength(1));
      // Next morning: the two due tomorrow were told; Newsdaily is new.
      await run(DateTime(2026, 12, 4, 9), subs);
      expect(notifier.shown.map((n) => n.title), ['2 renewals in 2 days · ₹768', 'Newsdaily renews in 2 days · ₹99']);
      // And the morning after: Newsdaily tomorrow, told already.
      await run(DateTime(2026, 12, 5, 9), subs);
      expect(notifier.shown, hasLength(2));
    });

    test('quiet hours hold them until they end (injected clock); the toggle stops them', () async {
      await prefs.write(Prefs.quietHours, const QuietHours(startMinute: 22 * 60, endMinute: 10 * 60));
      final first = await run(DateTime(2026, 12, 3, 9), [subs.first]);
      expect(first!.outcomes.values, [NudgeOutcome.deferred]);
      expect(notifier.shown, isEmpty);
      clock = DateTime(2026, 12, 3, 10, 1);
      final center = NudgeCenter(prefs: prefs, store: kv, notifier: notifier, now: () => clock);
      expect(await center.flush(), 1);
      expect(notifier.shown.single.title, 'Streamco renews in 2 days · ₹649');

      await prefs.write(Prefs.nudgeOn(NudgeKind.renewal), false);
      final off = await run(DateTime(2026, 12, 4, 10, 30), [subs[2]]);
      expect(off!.outcomes.values, [NudgeOutcome.off]);
    });

    test('"Not a subscription" stops its heads-ups', () async {
      await run(
        DateTime(2026, 12, 3, 9),
        [subs.first],
        choices: {ref('Streamco'): PayeeChoices(notSubscriptionAt: DateTime(2026, 12, 1))},
      );
      expect(notifier.shown, isEmpty);
    });
  });

  group('saved insights', () {
    test('the new fields round-trip; an older shape reads as none', () {
      final r = rec(
        'Streamco',
        64900,
        previous: 49900,
        changedAt: DateTime(2026, 11, 5, 9),
        lastId: 'txn-9',
        mandate: true,
      );
      final back = SavedRecurrence.fromJson(r.toJson())!;
      expect(
        (back.lastId, back.priceChangedAt, back.subscription, back.priceWentUp),
        ('txn-9', DateTime(2026, 11, 5, 9), true, true),
      );
      final old = {
        ...SavedInsights(computedAt: DateTime(2026, 12, 3), recurrences: [r]).toJson(),
        'v': 2,
      };
      expect(SavedInsights.fromJson(old), isNull);
    });

    test('the insights job marks subscriptions with insights\' rule (a SIP is not one)', () {
      Payment p(String id, int m, String payee, String category, int amount) => Payment(
        id: id,
        at: DateTime(2026, m, 5, 10),
        amountMinor: amount,
        flow: MoneyFlow.spend,
        category: category,
        payeeKey: payee,
        payee: payee,
      );
      final step = const InsightsEntry().run(
        JobContext(
          now: DateTime(2026, 12, 1),
          prefs: const PrefValues({}),
          payments: [
            for (var m = 8; m <= 11; m++) p('s$m', m, 'streamco', 'subscriptions', 64900),
            for (var m = 8; m <= 11; m++) p('f$m', m, 'fund', 'investments', 500000),
          ],
        ),
        null,
      );
      final byKey = {for (final r in step.state.recurrences) r.payeeKey: r};
      expect(byKey['streamco']!.subscription, isTrue);
      expect(byKey['streamco']!.lastId, 's11');
      expect(byKey['fund']!.subscription, isFalse);
    });
  });

  group('the page', () {
    late Prefs prefs;
    late SampleMoneySource source;
    late MoneyModel money;
    late StaticLinks links;

    Future<void> openPage(WidgetTester t) async {
      t.view.physicalSize = const Size(412 * 2, 1400 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      prefs = Prefs(MemoryKeyValueStore());
      source = SampleMoneySource(SampleState.data, prefs);
      money = MoneyModel(source);
      links = StaticLinks();
      addTearDown(() {
        links.dispose();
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
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: AppShell(
            pages: (go) => [
              for (final n in ['T0', 'T1', 'T2', 'T3']) Center(child: Text(n)),
            ],
            links: links,
            onRoute: opener.call,
            initialTab: 1,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(AppRoute.parseString('money://subscriptions'), const SubscriptionsRoute());
      links.open(const SubscriptionsRoute());
      await t.pumpAndSettle();
      expect(find.byType(SubscriptionsPage), findsOneWidget);
    }

    testWidgets('money://subscriptions: the monthly figure, renewals, a price rise, stopped ones collapsed', (t) async {
      await openPage(t);
      // (149 + 349 + 119) * 12 + 1,500 a year = ₹742 a month.
      expect(find.text('₹742'), findsOneWidget);
      expect(find.text('a month'), findsOneWidget);
      expect(find.text('4 renewing · next Video streaming in 2 days'), findsOneWidget);
      expect(find.text('Monthly · AutoPay'), findsNWidgets(2));
      expect(find.text('Next 26 Nov · in 2 days'), findsOneWidget);
      expect(find.text('Price went up '), findsOneWidget);
      expect(find.text('₹99'), findsOneWidget);
      expect(find.text('Next 14 Feb · in 82 days'), findsOneWidget);
      expect(find.text('Yearly'), findsOneWidget);
      expect(find.text('Index fund SIP'), findsNothing, reason: 'not a subscription');
      expect(find.text('Gym'), findsNothing, reason: 'stopped: collapsed');
      await t.tap(find.byKey(const ValueKey('subscriptions-stopped-toggle')));
      await t.pumpAndSettle();
      expect(find.text('Gym'), findsOneWidget);
      expect(find.text('Last paid 3 Aug'), findsOneWidget);
    });

    testWidgets('a tap opens the latest payment\'s sheet', (t) async {
      await openPage(t);
      await t.tap(find.text('Music streaming'));
      await t.pumpAndSettle();
      expect(find.byType(TxnSheet), findsOneWidget);
    });

    testWidgets('"Not a subscription" is remembered in payee memory and hides it; Undo brings it back', (t) async {
      await openPage(t);
      final row = find.byKey(const ValueKey('subscription-mobile plan-monthly'));
      await t.tap(find.descendant(of: row, matching: find.byType(PopupMenuButton<void>)));
      await t.pumpAndSettle();
      await t.tap(find.text('Not a subscription'));
      await t.pumpAndSettle();
      expect(find.text('Mobile plan'), findsNothing);
      expect(money.snapshot!.payees.of(ref('Mobile plan')).choices.notSubscription, isTrue);
      // (149 + 119) * 12 + 1,500 = ₹393 a month.
      expect(find.text('₹393'), findsOneWidget);
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(find.text('Mobile plan'), findsOneWidget);
      expect(money.snapshot!.payees.of(ref('Mobile plan')).choices.notSubscription, isFalse);
    });

    testWidgets('no subscriptions yet: says how they are found', (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: SubscriptionsView(data: snap(), payees: SampleMoneySource(), openPayment: (_, _) async {}),
        ),
      );
      expect(find.text('No subscriptions found yet'), findsOneWidget);
      expect(find.textContaining('Track from'), findsOneWidget);
    });

    testWidgets('before insights saved them: still looking, not "none found"', (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: SubscriptionsView(data: snap(saved: false), payees: SampleMoneySource(), openPayment: (_, _) async {}),
        ),
      );
      expect(find.text('Looking for subscriptions…'), findsOneWidget);
      expect(find.text('No subscriptions found yet'), findsNothing);
    });

    testWidgets('"Not subscriptions" lists the hidden ones collapsed; "Show again" brings one back', (t) async {
      await openPage(t);
      expect(find.byKey(const ValueKey('subscriptions-hidden')), findsNothing);
      await source.setNotSubscription(ref('Mobile plan'), not: true);
      await t.pumpAndSettle();
      expect(find.text('Not subscriptions'), findsOneWidget);
      expect(find.text('Mobile plan'), findsNothing, reason: 'collapsed');
      await t.tap(find.byKey(const ValueKey('subscriptions-hidden-toggle')));
      await t.pumpAndSettle();
      expect(find.text('Mobile plan'), findsOneWidget);
      await t.tap(find.text('Show again'));
      await t.pumpAndSettle();
      expect(money.snapshot!.payees.of(ref('Mobile plan')).choices.notSubscription, isFalse);
      expect(find.byKey(const ValueKey('subscriptions-hidden')), findsNothing);
      expect(find.byKey(const ValueKey('subscription-mobile plan-monthly')), findsOneWidget);
    });
  });
}
