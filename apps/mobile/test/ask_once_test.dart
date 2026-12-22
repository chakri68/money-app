// All payees, UPI ids and amounts in this file are synthetic test data.
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/ask_once.dart';
import 'package:money_app/app/insights.dart' show AnomalyReason, paymentsOf;
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_actions.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/quick_labels.dart' show newPaymentTag;
import 'package:money_app/app/routes.dart';
import 'package:money_app/app/snapshot.dart';

final now = DateTime(2026, 12, 15, 12);

var _n = 0;

/// A posted spend as the loader lists it: [merchant] is the model's name.
Txn spend(
  String title,
  DateTime at, {
  String? merchant,
  String? raw,
  Category category = Category.other,
  bool chosen = false,
  bool credit = false,
  int minor = 42000,
  bool named = true,
}) => Txn(
  id: 't${_n++}',
  at: at,
  title: title,
  amountMinor: minor,
  category: category,
  categoryChosen: chosen,
  credit: credit,
  merchant: merchant,
  payee: raw,
  named: named,
);

PayeeRef ref(String name) => PayeeRef.named(name, credit: false)!;

/// Payee memory's writes, recorded.
class FakePayees implements PayeeActions {
  final asked = <PayeeRef>[];
  final chosen = <(PayeeRef, Category?)>[];
  final choices = <PayeeRef, PayeeChoices>{};
  DateTime Function() now = DateTime.now;
  var fail = false;

  @override
  Future<void> markAsked(PayeeRef payee) async => asked.add(payee);

  @override
  Future<Undo> chooseCategory(PayeeRef payee, Category? category, {Txn? on}) async {
    if (fail) throw StateError('ledger closed');
    chosen.add((payee, category));
    choices[payee] = PayeeChoices(category: category, categoryAt: now());
    return () async {};
  }

  final renamed = <(PayeeRef, String?)>[];
  @override
  Future<void> rename(PayeeRef payee, String? name) async => renamed.add((payee, name));
  @override
  Future<void> setFine(PayeeRef payee, AnomalyReason reason, {required bool fine, int? amountMinor}) async {}

  @override
  Future<Undo> markUnusualFine(Txn txn) async => () async {};
  @override
  Future<void> setUsualAmount(PayeeRef payee, int? amountMinor) async {}
  @override
  Future<void> setNotSubscription(PayeeRef payee, {required bool not}) async {}

  final hidden = <(PayeeRef, bool, bool)>[];
  @override
  Future<Undo> hidePayee(PayeeRef payee, {bool all = true, bool hide = true}) async {
    hidden.add((payee, all, hide));
    return () async {};
  }
}

void main() {
  group('who is asked', () {
    final cafe = spend('Acme Cafe', now.subtract(const Duration(hours: 2)), merchant: 'Acme Cafe');

    test('a new business in Other is asked, with three likely categories', () {
      final c = askCandidates([cafe], const {}, now: now).single;
      expect((c.payee, c.txnId, c.guess), (ref('Acme Cafe'), cafe.id, null));
      expect(c.options, [
        Category.food,
        Category.groceries,
        Category.shopping,
      ], reason: 'nothing spent yet: the fallback');
    });

    test('a stored profile (any choice, a raw-key match after a rename, or asked before) is not new', () {
      // payeeChoicesOf finds a renamed payee's profile by its raw key and
      // keys it under the new name: that is what [stored] holds.
      for (final choices in [
        const PayeeChoices(),
        PayeeChoices(askedCategoryAt: now.subtract(const Duration(days: 40))),
        const PayeeChoices(usualMinor: 100),
      ]) {
        expect(askCandidates([cafe], {ref('Acme Cafe'): choices}, now: now), isEmpty);
      }
    });

    test('people, placeholders, transfers, investments, credits and chosen ones are never asked', () {
      final h = now.subtract(const Duration(hours: 1));
      final never = [
        // A personal UPI id the model did not name (a person).
        spend('Rahul Sharma', h, raw: 'rahul.sharma@okaxis'),
        spend('UPI ••0101', h, raw: '9876500101@ybl'),
        // A plain name without the model's: maybe a person.
        spend('Asha Rao', h, raw: 'ASHA RAO'),
        // Another payment to them shows transfers.
        spend('Bluebank Securities', h, merchant: 'Bluebank Securities'),
        spend(
          'Bluebank Securities',
          h.subtract(const Duration(days: 2)),
          merchant: 'Bluebank Securities',
          category: Category.investments,
        ),
        spend('Kite Store', h, merchant: 'Kite Store', credit: true, category: Category.income),
        spend('Lamp Shop', h, merchant: 'Lamp Shop', chosen: true),
        // A hand entry without a payee has no payee ref.
        spend('Payment', h, named: false),
        // A hand entry with a typed payee (often a person): the manual
        // reading names it, so it looks like a "merchant".
        Txn(
          id: 'manual-ravi',
          at: h,
          title: 'Ravi',
          amountMinor: 50000,
          category: Category.other,
          merchant: 'Ravi',
          payee: 'Ravi',
          source: TxnSource.manual,
          entry: const TxnEntry(id: 'manual:1', payee: 'Ravi'),
        ),
        // A payee key too long for a tag.
        spend('Shop ${'x' * 200}', h, merchant: 'Shop ${'x' * 200}'),
      ];
      expect(askCandidates(never, const {}, now: now), isEmpty);
    });

    test('a business named by its counterparty shape alone is asked', () {
      final h = now.subtract(const Duration(hours: 1));
      expect(
        askCandidates(
          [spend('Acmestyle', h, raw: 'acmestyle.40912345@okicici'), spend('Zenfoods', h, raw: 'ZENFOODS PVT LTD')],
          const {},
          now: now,
        ).map((c) => c.payee.key),
        unorderedEquals(['acmestyle', 'zenfoods']),
      );
    });

    test('only a recent payment to a payee first paid lately', () {
      final old = spend('Acme Cafe', now.subtract(const Duration(days: 8)), merchant: 'Acme Cafe');
      expect(askCandidates([old], const {}, now: now), isEmpty, reason: 'its payment is over a week old');
      final longKnown = [cafe, spend('Acme Cafe', now.subtract(const Duration(days: 45)), merchant: 'Acme Cafe')];
      expect(askCandidates(longKnown, const {}, now: now), isEmpty, reason: 'paid for over a month: not new');
    });

    test('the best guess is another payment the model placed; then what the user spends on most', () {
      final h = now.subtract(const Duration(hours: 1));
      final txns = [
        spend('Mart Seven', h, merchant: 'Mart Seven'),
        spend('Mart Seven', h.subtract(const Duration(days: 3)), merchant: 'Mart Seven', category: Category.groceries),
        for (var i = 0; i < 3; i++) spend('Rail Co', h.subtract(Duration(days: 10 + i)), category: Category.transport),
        for (var i = 0; i < 2; i++) spend('Bill Co', h.subtract(Duration(days: 20 + i)), category: Category.bills),
      ];
      final c = askCandidates(txns, const {}, now: now).single;
      expect(c.guess, Category.groceries);
      expect(c.options, [Category.groceries, Category.transport, Category.bills]);
      expect(likelyCategories(paymentsOf(txns), now: now).take(3), [
        Category.transport,
        Category.bills,
        Category.groceries,
      ]);
    });

    test('most recent first', () {
      final a = spend('Alpha Diner', now.subtract(const Duration(hours: 5)), merchant: 'Alpha Diner');
      final b = spend('Beta Bakes', now.subtract(const Duration(hours: 1)), merchant: 'Beta Bakes');
      expect(askCandidates([a, b], const {}, now: now).map((c) => c.name), ['Beta Bakes', 'Alpha Diner']);
    });

    test('the question: title, a tap to the category picker, a button per option, a tag per payee', () {
      final n = askNudge(askCandidates([cafe], const {}, now: now).single, now: now);
      expect(n.kind, NudgeKind.askCategory);
      expect(n.title, 'Acme Cafe: which category?');
      expect(askCandidates([cafe], const {}, now: now).single.toString(), isNot(contains('acme')));
      expect(n.body, startsWith('₹420 on 15 Dec.'));
      expect(n.route, TxnRoute(cafe.id!, section: TxnSection.category));
      expect(n.route!.toUri().toString(), 'money://txn/${cafe.id}?section=category');
      expect(n.actions.map((a) => (a.id, a.label)), [
        ('cat:food', 'Food'),
        ('cat:groceries', 'Groceries'),
        ('cat:shopping', 'Shopping'),
      ]);
      expect((n.tag, n.dedupeKey), ('ask:acme cafe', 'ask:acme cafe'));
      expect(payeeOfAskTag(n.tag), ref('Acme Cafe'));
      expect(categoryOfAction('cat:groceries'), Category.groceries);
      expect(categoryOfAction('cat:income'), isNull);
      expect(categoryOfAction('paid'), isNull);
    });

    test('the title names the guess', () {
      final c = AskCandidate(
        payee: ref('Mart Seven'),
        name: 'Mart Seven',
        txnId: 't',
        at: now,
        amountMinor: 100,
        guess: Category.groceries,
        options: [Category.groceries],
      );
      expect(askNudge(c, now: now).title, 'Mart Seven → Groceries?');
    });
  });

  group('asking, one an hour', () {
    late MemoryKeyValueStore kv;
    late MemoryNudgeNotifier notifier;
    late MemoryJobScheduler jobs;
    late FakePayees payees;
    late DateTime clock;
    late Prefs prefs;
    late NudgeCenter center;
    final notLive = <String>{};

    setUp(() {
      kv = MemoryKeyValueStore();
      notifier = MemoryNudgeNotifier();
      jobs = MemoryJobScheduler();
      payees = FakePayees()..now = () => clock;
      notLive.clear();
      clock = now;
      prefs = Prefs(kv);
      center = NudgeCenter(prefs: prefs, store: kv, notifier: notifier, jobs: jobs, now: () => clock);
    });

    /// A payment's live SMS event: one per payment.
    int eventOf(String id) => id.hashCode & 0xffffff;
    AskOnce ask() => AskOnce(
      center: center,
      payees: payees,
      jobs: jobs,
      liveEvents: (id) async => notLive.contains(id) ? const [] : [eventOf(id)],
    );

    final h = now.subtract(const Duration(hours: 3));
    final txns = [
      spend('Alpha Diner', h, merchant: 'Alpha Diner'),
      spend('Beta Bakes', h.add(const Duration(hours: 1)), merchant: 'Beta Bakes'),
    ];
    Map<PayeeRef, PayeeChoices> stored() => {for (final p in payees.asked) p: PayeeChoices(askedCategoryAt: clock)};

    test('asks about the most recent, marks it asked, and the next waits an hour', () async {
      expect(await ask().run(txns, stored(), now: clock), NudgeOutcome.shown);
      expect(notifier.shown.single.title, 'Beta Bakes: which category?');
      expect(notifier.shown.single.actions.length, 3);
      expect(notifier.shown.single.tag, 'ask:beta bakes');
      expect(payees.asked, [ref('Beta Bakes')]);
      expect(jobs.scheduled[JobKind.ask], now.add(const Duration(hours: 1)));

      // Another ledger change within the hour: rate limited, not marked.
      clock = now.add(const Duration(minutes: 10));
      expect(await ask().run(txns, stored(), now: clock), NudgeOutcome.rateLimited);
      expect(payees.asked, [ref('Beta Bakes')]);
      expect(jobs.scheduled[JobKind.ask], clock.add(const Duration(hours: 1)));

      // The ask job an hour later.
      clock = now.add(const Duration(hours: 1, minutes: 11));
      expect(await ask().run(txns, stored(), now: clock), NudgeOutcome.shown);
      expect(notifier.shown.last.title, 'Alpha Diner: which category?');
      expect(payees.asked, [ref('Beta Bakes'), ref('Alpha Diner')]);

      // Everyone asked: nothing more, ever.
      jobs.scheduled.clear();
      clock = clock.add(const Duration(hours: 2));
      expect(await ask().run(txns, stored(), now: clock), isNull);
      expect(notifier.shown, hasLength(2));
      expect(jobs.scheduled, isEmpty);
    });

    test('quiet hours hold one question (marked asked); the next waits for it', () async {
      clock = DateTime(2026, 12, 15, 23);
      expect(await ask().run(txns, stored(), now: clock), NudgeOutcome.deferred);
      expect(notifier.shown, isEmpty);
      expect(payees.asked, [ref('Beta Bakes')]);
      final morning = DateTime(2026, 12, 16, 8);
      expect(await center.heldUntil(NudgeKind.askCategory), morning);
      expect(jobs.scheduled[JobKind.ask], morning.add(const Duration(hours: 1)));

      // Another run at night: nothing posted while one is held.
      clock = DateTime(2026, 12, 16, 1);
      expect(await ask().run(txns, stored(), now: clock), isNull);
      expect(payees.asked, hasLength(1));
      expect(jobs.scheduled[JobKind.ask], morning.add(const Duration(hours: 1)));
    });

    test(
      'a held question past its end (the flush is late) shows now; the next is never scheduled in the past',
      () async {
        clock = DateTime(2026, 12, 15, 23);
        expect(await ask().run(txns, stored(), now: clock), NudgeOutcome.deferred);
        // 10:00 next day, no flush ran (Doze held it).
        clock = DateTime(2026, 12, 16, 10);
        final late = [
          for (final t in txns) t,
          spend('Gamma Grill', clock.subtract(const Duration(hours: 1)), merchant: 'Gamma Grill'),
        ];
        final outcome = await ask().run(late, stored(), now: clock);
        expect(notifier.shown.map((n) => n.tag), ['ask:beta bakes'], reason: 'the held one, flushed');
        expect(outcome, NudgeOutcome.rateLimited);
        expect(jobs.scheduled[JobKind.ask], clock.add(const Duration(hours: 1)));
        expect(await center.heldUntil(NudgeKind.askCategory), isNull);
      },
    );

    test("the question replaces that payment's new-payment notification (one per payment)", () async {
      expect(await ask().run(txns, stored(), now: clock), NudgeOutcome.shown);
      expect(notifier.shown.single.tag, 'ask:beta bakes');
      expect(notifier.cancelled, [
        NudgeCenter.notificationId(NudgeKind.newPayment, newPaymentTag(eventOf(txns[1].id!))),
      ]);
    });

    test('only payments captured live are asked about', () async {
      notLive.add(txns[1].id!);
      expect(await ask().run(txns, stored(), now: clock), NudgeOutcome.shown);
      expect(notifier.shown.single.tag, 'ask:alpha diner');
      notLive.add(txns[0].id!);
      expect(
        await AskOnce(
          center: center,
          payees: FakePayees(),
          jobs: jobs,
          liveEvents: (_) async => const [],
        ).run(txns, const {}, now: clock),
        isNull,
      );
    });

    test('at most three questions a day; the rest wait for tomorrow', () async {
      final today = {
        for (final n in ['one', 'two', 'three'])
          ref(n): PayeeChoices(askedCategoryAt: now.subtract(const Duration(hours: 1))),
      };
      expect(await ask().run(txns, today, now: clock), isNull);
      expect(notifier.shown, isEmpty);
      expect(jobs.scheduled[JobKind.ask], DateTime(2026, 12, 16));
      // Asked yesterday does not count.
      final yesterday = {
        for (final e in today.entries) e.key: PayeeChoices(askedCategoryAt: now.subtract(const Duration(days: 1))),
      };
      expect(await ask().run(txns, yesterday, now: clock), NudgeOutcome.shown);
    });

    test('the kind turned off: nobody asked, nothing scheduled', () async {
      await prefs.write(Prefs.nudgeOn(NudgeKind.askCategory), false);
      expect(await ask().run(txns, stored(), now: clock), isNull);
      expect(notifier.shown, isEmpty);
      expect(payees.asked, isEmpty);
      expect(jobs.scheduled, isEmpty);
    });

    test('answered in the app: the question goes (shown or held)', () async {
      await ask().run(txns, stored(), now: clock);
      await askAnswered(center, ref('Beta Bakes'));
      expect(notifier.cancelled.last, NudgeCenter.notificationId(NudgeKind.askCategory, 'ask:beta bakes'));
    });

    test('answered in the app: taps on that question not yet applied are dropped', () async {
      final inbox = NudgeActionInbox(kv);
      await inbox.add(NudgeKind.askCategory, 'ask:beta bakes', 'cat:food', clock);
      await inbox.add(NudgeKind.askCategory, 'ask:alpha diner', 'cat:food', clock, n: 1);
      await askAnswered(center, ref('Beta Bakes'), taps: inbox);
      expect((await inbox.pending()).taps.map((t) => t.tag), ['ask:alpha diner']);
    });

    group('a button tapped on the notification', () {
      late NudgeActionInbox inbox;
      setUp(() => inbox = NudgeActionInbox(kv));

      Future<int> apply() => applyNudgeActions(
        inbox,
        center: center,
        handlers: {
          NudgeKind.askCategory: AskCategoryAnswers(
            payees,
            choicesOf: (p) async => payees.choices[p],
            startedAt: clock,
          ),
        },
        now: clock,
      );

      test('chooses the category through payee memory, cancels the question, and is applied once', () async {
        await ask().run(txns, stored(), now: clock);
        await inbox.add(NudgeKind.askCategory, 'ask:beta bakes', 'cat:food', clock);
        expect(await apply(), 1);
        expect(payees.chosen, [(ref('Beta Bakes'), Category.food)]);
        expect(notifier.cancelled.last, NudgeCenter.notificationId(NudgeKind.askCategory, 'ask:beta bakes'));
        expect(kv.entries.keys.where((k) => k.startsWith(NudgeActionInbox.prefix)), isEmpty);
        // The job runs again: nothing left to apply.
        expect(await apply(), 0);
        expect(payees.chosen, hasLength(1));
      });

      test('tapped twice: both applied in order, the later wins; the same choice again is harmless', () async {
        await inbox.add(NudgeKind.askCategory, 'ask:beta bakes', 'cat:shopping', clock.add(const Duration(seconds: 2)));
        await inbox.add(NudgeKind.askCategory, 'ask:beta bakes', 'cat:food', clock, n: 1);
        await inbox.add(
          NudgeKind.askCategory,
          'ask:beta bakes',
          'cat:food',
          clock.add(const Duration(seconds: 1)),
          n: 2,
        );
        expect(await apply(), 3);
        expect(payees.chosen.map((c) => c.$2), [Category.food, Category.food, Category.shopping]);
      });

      test('a choice made after the tap and before the run wins; the tap is skipped', () async {
        await inbox.add(NudgeKind.askCategory, 'ask:beta bakes', 'cat:food', clock);
        payees.choices[ref('Beta Bakes')] = PayeeChoices(
          category: Category.groceries,
          categoryAt: clock.add(const Duration(minutes: 1)),
        );
        clock = clock.add(const Duration(minutes: 5));
        await apply();
        expect(payees.chosen, isEmpty);
        expect((await inbox.pending()).taps, isEmpty);
      });

      test('a failing write keeps the tap for the next run; one failing for a week is dropped', () async {
        await inbox.add(NudgeKind.askCategory, 'ask:beta bakes', 'cat:food', clock);
        payees.fail = true;
        expect(await apply(), 0);
        expect((await inbox.pending()).taps, hasLength(1));
        clock = clock.add(const Duration(days: 8));
        expect(await apply(), 0);
        expect((await inbox.pending()).taps, isEmpty);
      });

      test('unreadable taps, kinds without a handler and taps naming nothing are deleted unapplied', () async {
        kv.entries['${NudgeActionInbox.prefix}0000000000001-0'] = 'not json';
        kv.entries['${NudgeActionInbox.prefix}0000000000002-0'] = '{"kind":"spam","tag":"x","action":"y","at":2}';
        await inbox.add(NudgeKind.billDue, 'bill:x', 'paid', clock);
        await inbox.add(NudgeKind.askCategory, 'nope', 'cat:food', clock, n: 1);
        await inbox.add(NudgeKind.askCategory, 'ask:beta bakes', 'cat:nothing', clock, n: 2);
        await apply();
        expect(payees.chosen, isEmpty);
        expect(kv.entries.keys.where((k) => k.startsWith(NudgeActionInbox.prefix)), isEmpty);
      });
    });
  });

  group('nudge actions travel with the nudge', () {
    test('a held nudge keeps its actions; at most three; ids are checked', () {
      final n = Nudge(
        kind: NudgeKind.askCategory,
        title: 't',
        body: 'b',
        dedupeKey: 'ask:x',
        createdAt: now,
        actions: [
          for (final c in ['a', 'b', 'c', 'd']) NudgeAction('cat:$c', c.toUpperCase()),
        ],
      );
      expect(n.actions.map((a) => a.id), ['cat:a', 'cat:b', 'cat:c']);
      final back = Nudge.fromJson(n.toJson())!;
      expect(back.actions, n.actions);
      expect(Nudge.fromJson({...n.toJson()}..remove('actions'))!.actions, isEmpty);
      expect(() => NudgeAction('Cat Food', 'x'), throwsArgumentError);
      expect(NudgeAction('x', 'A very long label for a button').label.length, NudgeAction.maxLabel);
    });
  });
}
