// All payees, UPI ids and amounts in this file are synthetic test data.
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/ask_once.dart' show askCandidates;
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_actions.dart';
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/quick_labels.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_domain/money_domain.dart' show PersonHandles;
import 'package:money_ingestion/money_ingestion.dart' show PayRail, railIn;

final now = DateTime(2026, 12, 15, 12);

/// A payment read from a message to [payee] (a UPI id by default: a
/// person's), [minutes] before [now].
Txn pay(
  String id, {
  String payee = 'ramesh.kumar@okexample',
  String? merchant,
  int amount = 14000,
  int minutes = 30,
  bool credit = false,
  bool transfer = false,
  TxnSource source = TxnSource.ai,
  bool verified = true,
  bool chosen = false,
  TxnEntry? entry,
  String? title,
  bool? modelRead,
  bool upi = false,
  bool mandate = false,
}) => Txn(
  id: id,
  at: now.subtract(Duration(minutes: minutes)),
  title: title ?? 'Ramesh Kumar',
  payee: payee,
  merchant: merchant,
  amountMinor: amount,
  category: Category.other,
  credit: credit,
  transfer: transfer,
  source: source,
  verified: verified,
  categoryChosen: chosen,
  entry: entry,
  modelRead: modelRead,
  upi: upi,
  mandate: mandate,
);

/// Labelling's writes in memory.
class _Writes implements LabelWrites {
  final payment = <String, Category>{};
  final payees = <PayeeRef, PayeeChoices>{};

  @override
  Future<Category?> paymentCategory(String txnId) async => payment[txnId];
  @override
  Future<void> setPaymentCategory(String txnId, Category? c) async =>
      c == null ? payment.remove(txnId) : payment[txnId] = c;
  @override
  Future<PayeeChoices?> payeeChoices(PayeeRef p) async => payees[p];
  @override
  Future<void> setPayeeName(PayeeRef p, String? name) async =>
      payees[p] = PayeeChoices(category: payees[p]?.category, displayName: name);
  @override
  Future<void> setPayeeCategory(PayeeRef p, Category? c) async =>
      payees[p] = PayeeChoices(category: c, displayName: payees[p]?.displayName);
}

void main() {
  final rapido = QuickLabel('Rapido', Category.transport);
  final uber = QuickLabel('Uber', Category.transport);
  final ola = QuickLabel('Ola', Category.transport);
  final chai = QuickLabel('Chai stall', Category.food, remember: true);

  group('which payments (quickLabelable)', () {
    bool ok(
      Txn t, {
      PayeeChoices? stored,
      List<PersonHandles> people = const [],
      List<String> names = const [],
      String? own,
    }) => quickLabelable(t, stored, people, names: names, ownUpiId: own);

    test("a UPI payment to a person's id, or a masked one, read from a message", () {
      expect(ok(pay('t1')), isTrue);
      expect(ok(pay('t2', payee: 'UPI/P2A/123456/RAMESH K')), isTrue, reason: 'the word UPI in a narration');
      expect(ok(pay('t3', payee: '9876543210@ybl', title: 'UPI ••3210')), isTrue);
    });

    test('"Sent Rs… To NAME … Ref <12 digits>": UPI by its reference; a plain name is no business name', () {
      // The synthetic shape: "Sent Rs.140.00 From Bank A/C *1234 To REKHA On 15/12/26 Ref 512345678901".
      final rekha = pay('t1', payee: 'REKHA', title: 'Rekha', upi: true);
      expect(isUpiReference('512345678901'), isTrue);
      expect(isUpiReference('5123 4567 8901'), isTrue);
      expect(isUpiReference('12345'), isFalse);
      expect(isUpiReference(null), isFalse);
      expect(ok(rekha), isTrue);
      expect(
        ok(pay('t2', payee: 'REKHA', title: 'Rekha')),
        isFalse,
        reason: 'no UPI reference, id or word',
      );
      expect(ok(pay('t3', payee: 'ACME TRADERS PVT LTD', title: 'Acme Traders', upi: true)), isFalse);
      expect(ok(pay('t4', payee: 'REKHA', title: 'Rekha', upi: true, merchant: 'Rekha Stores')), isFalse);
      // Someone the owner knows, by name (no UPI id to match): the same name, or their first name.
      expect(ok(rekha, names: ['Rekha Sharma']), isFalse);
      expect(ok(rekha, names: ['rekha']), isFalse);
      expect(ok(rekha, names: ['Asha Rao']), isTrue);
      expect(
        ok(
          pay('t5', payee: 'REKHA S', title: 'Rekha S', upi: true),
          names: ['Rekha Sharma'],
        ),
        isTrue,
      );
    });

    test('UPI by the message: its wording, or an account with a name and a 12-digit reference', () {
      // Synthetic message shapes.
      PayRail? rail(String body) => railIn(body);
      const sent = 'Sent Rs.140.00 From Bank A/C *1234 To REKHA On 15/12/26 Ref 512345678901 Not You? Call 1800';
      expect(rail(sent), PayRail.account);
      expect(upiByReading(rail: rail(sent), reference: '512345678901', counterparty: 'REKHA'), isTrue);
      expect(upiByReading(rail: rail(sent), reference: '512345678901', counterparty: null), isFalse);
      expect(upiByReading(rail: rail(sent), reference: 'AB12', counterparty: 'REKHA'), isFalse);
      expect(rail('Rs.140 debited from A/c *1234 to VPA rekha@okexample'), PayRail.upi);
      expect(rail('Rs.140 debited from a/c *1234 UPI Ref 512345678901'), PayRail.upi);
      expect(upiByReading(rail: PayRail.upi), isTrue, reason: 'UPI wording counts on its own');
      for (final other in [
        'Rs.2000 withdrawn at ATM from A/c *1234 Ref 512345678901',
        'Rs.648 spent on Card x2391 at TESTSHOP Ref 512345678901',
        'Rs.648 debited from A/c *1234 POS TESTSHOP Ref 512345678901',
        'Rs.900 sent via IMPS from A/c *1234 to REKHA Ref 512345678901',
        'Rs.900 NEFT from A/c *1234 to REKHA Ref 512345678901',
        'Rs.900000 RTGS from A/c *1234 to ACME Ref 512345678901',
      ]) {
        expect(rail(other), PayRail.other, reason: other);
        expect(upiByReading(rail: rail(other), reference: '512345678901', counterparty: 'REKHA'), isFalse);
      }
      expect(rail('Write to support@bank.com about your A/c'), PayRail.account, reason: 'an email is no UPI id');
      expect(rail('Your OTP is 1234'), isNull);
    });

    test('never a mandate (AutoPay), nor a payment to the owner\'s own UPI id', () {
      expect(ok(pay('t1', mandate: true)), isFalse);
      expect(ok(pay('t2'), own: 'Ramesh.Kumar@okexample'), isFalse);
      expect(ok(pay('t3'), own: 'me@okexample'), isTrue);
    });

    test('never a business: the model named it, or its UPI id has a store or gateway part', () {
      expect(ok(pay('t1', merchant: 'Acme Cafe')), isFalse);
      expect(ok(pay('t2', payee: 'acmecafe.40912345@okicici')), isFalse);
      expect(ok(pay('t3', payee: 'acme.rzp@okaxis')), isFalse);
    });

    test('never a credit, a transfer, a hand entry, a chosen category, an investment, or not UPI', () {
      expect(ok(pay('t1', credit: true)), isFalse);
      expect(ok(pay('t2', transfer: true)), isFalse);
      expect(ok(pay('t3', entry: const TxnEntry(id: 'manual:1'))), isFalse);
      expect(ok(pay('t4', chosen: true)), isFalse);
      expect(ok(pay('t5', payee: 'RAMESH K')), isFalse, reason: 'no UPI id or word: an IMPS or a card');
      expect(ok(pay('t6').copyWith(category: Category.investments)), isFalse);
      expect(ok(pay('t7').labelledAs(const TxnLabel('Rapido'))), isFalse, reason: 'labelled already');
    });

    test('never a payee with a stored category (chosen for every payment to them)', () {
      expect(ok(pay('t1'), stored: const PayeeChoices(category: Category.transport)), isFalse);
      // Asked before, nothing chosen: still offered.
      expect(ok(pay('t1'), stored: PayeeChoices(askedCategoryAt: now)), isTrue);
    });

    test('never someone the owner knows: by their UPI id, or one named after their phone', () {
      final ramesh = PersonHandles(1, vpas: const {'ramesh.kumar@okexample'});
      expect(ok(pay('t1'), people: [ramesh]), isFalse);
      final asha = PersonHandles(2, phone: '+919876543210');
      expect(ok(pay('t2', payee: '9876543210@ybl'), people: [asha]), isFalse);
      expect(ok(pay('t3', payee: '9876500000@ybl'), people: [asha]), isTrue);
    });
  });

  group('when to ask (quickLabelCandidates)', () {
    List<String?> ids(List<Txn> txns, {bool model = true}) => [
      for (final t in quickLabelCandidates(
        withLabelOptions(txns, [rapido], stored: const {}, people: const [], now: now),
        now: now,
        modelInstalled: model,
      ))
        t.id,
    ];

    test('within 3 hours, newest first; never an older payment', () {
      expect(ids([pay('old', minutes: 3 * 60 + 1), pay('a', minutes: 90), pay('b', minutes: 70)]), ['b', 'a']);
    });

    test('only once its reading settled: the model read it, no model, or an hour passed', () {
      final waiting = pay('w', source: TxnSource.parser, verified: false, minutes: 20);
      expect(ids([waiting]), isEmpty);
      expect(ids([waiting], model: false), ['w']);
      expect(ids([pay('w', source: TxnSource.parser, verified: false, minutes: 61)]), ['w']);
    });

    test('a confirmed format\'s reading waits for the model too: only the model names a merchant', () {
      final byFormat = pay('f', source: TxnSource.rule, minutes: 20, modelRead: false);
      expect(ids([byFormat]), isEmpty);
      expect(ids([byFormat], model: false), ['f']);
      expect(ids([pay('f', source: TxnSource.rule, minutes: 20, modelRead: true)]), ['f']);
      expect(ids([pay('f', source: TxnSource.rule, minutes: 61, modelRead: false)]), ['f']);
    });

    test('nothing without labels', () {
      expect(
        withLabelOptions([pay('a')], const [], stored: const {}, people: const [], now: now).single.labelOptions,
        isEmpty,
      );
    });
  });

  group('the labels offered (orderLabels)', () {
    test('the most used in the last 30 days first; ties in the owner\'s order', () {
      final labels = [rapido, uber, ola, chai];
      final used = [
        pay('1', minutes: 60).labelledAs(const TxnLabel('Ola')),
        pay('2', minutes: 120).labelledAs(const TxnLabel('ola')),
        pay('3', minutes: 180).labelledAs(const TxnLabel('Uber')),
        // Older than 30 days: not counted.
        for (var i = 0; i < 5; i++) pay('old$i', minutes: 31 * 24 * 60).labelledAs(const TxnLabel('Chai stall')),
      ];
      expect(orderLabels(labels, used, now: now), [ola, uber, rapido, chai]);
      expect(orderLabels(labels, const [], now: now), labels);
    });

    test('the notification has the first two and "Other…"; its tag, route and lock-screen kind', () {
      final t = pay('sms-7').copyWith(labelOptions: [ola, uber, rapido, chai]);
      final n = quickLabelNudge(t, now: now);
      expect(n.kind, NudgeKind.quickLabel);
      expect(n.title, '₹140 to Ramesh Kumar');
      expect(n.tag, 'label:sms-7');
      expect(n.route?.toUri().toString(), 'money://txn/sms-7');
      expect([for (final a in n.actions) a.label], ['Ola', 'Uber', 'Other…']);
      expect(n.actions.last.route?.toUri().toString(), 'money://txn/sms-7?section=category');
      expect(labelOfAction(n.actions.first.id, [rapido, uber, ola]), ola, reason: 'reordered since: still Ola');
      expect(labelOfAction(n.actions.first.id, [rapido, uber]), isNull, reason: 'deleted since');
      expect(quickLabelAction(QuickLabel('OLA', Category.food)), quickLabelAction(ola), reason: 'case aside');
    });
  });

  group('any spend left as Other (T21)', () {
    /// A synthetic card payment read from a message, [minutes] before [now].
    Txn card(
      String id, {
      String title = 'Acme Store',
      Category category = Category.other,
      bool chosen = false,
      bool credit = false,
      bool transfer = false,
      String? paysCard,
      TxnSource source = TxnSource.ai,
      bool verified = true,
      bool named = true,
      TxnEntry? entry,
      int minutes = 30,
    }) => Txn(
      id: id,
      at: now.subtract(Duration(minutes: minutes)),
      title: named ? title : 'Payment',
      named: named,
      payee: named ? 'ACME STORE' : null,
      merchant: named ? title : null,
      amountMinor: 46000,
      category: category,
      categoryChosen: chosen,
      credit: credit,
      transfer: transfer,
      paysCard: paysCard,
      source: source,
      verified: verified,
      entry: entry,
      // As the loader labels an account: its institution and last four.
      account: 'Testbank ••2391',
    );

    test('eligible: a validated card spend still Other; never a known category, a transfer, income or provisional', () {
      bool ok(Txn t, {List<PersonHandles> people = const [], List<String> names = const []}) =>
          leftAsOther(t, people, names: names);
      expect(ok(card('c1')), isTrue);
      expect(ok(card('c1', source: TxnSource.rule)), isTrue, reason: 'a confirmed format');
      expect(ok(card('c2', category: Category.food)), isFalse, reason: 'the model knew it');
      expect(ok(card('c3', chosen: true)), isFalse, reason: 'chosen for it or its payee (payee memory)');
      expect(ok(card('c3', category: Category.other, chosen: true)), isFalse, reason: 'the owner chose Other');
      expect(ok(card('c4', transfer: true, paysCard: '2391')), isFalse, reason: 'a card bill');
      expect(ok(card('c5', credit: true)), isFalse, reason: 'income');
      expect(ok(card('c6', source: TxnSource.parser, verified: false)), isFalse, reason: 'provisional');
      expect(ok(card('c7', verified: false)), isFalse, reason: 'the reading did not pass validation');
      expect(
        ok(
          card(
            'c8',
            source: TxnSource.manual,
            entry: const TxnEntry(id: 'e1', payee: 'Acme Store'),
          ),
        ),
        isFalse,
        reason: 'by hand',
      );
      expect(ok(card('c9').labelledAs(const TxnLabel('Rapido'))), isFalse, reason: 'labelled');
      expect(
        ok(card('c10', title: 'Asha'), names: ['Asha Rao']),
        isFalse,
        reason: 'someone the owner knows',
      );
      // A self transfer: paid to the owner's own UPI id.
      expect(leftAsOther(pay('u1'), const [], ownUpiId: 'ramesh.kumar@okexample'), isFalse);
    });

    test('offered labels and asked once settled; a UPI payment to a person is one candidate, not two', () {
      final txns = withLabelOptions(
        [card('c1'), card('food', category: Category.food), pay('u1')],
        [rapido, uber, ola],
        stored: const {},
        people: const [],
        now: now,
      );
      expect([for (final t in txns) t.labelOptions.isNotEmpty], [true, false, true]);
      expect(quickLabelable(txns.last, null, const []) && leftAsOther(txns.last, const []), isTrue, reason: 'both');
      final asked = quickLabelCandidates(txns, now: now, modelInstalled: true);
      expect([for (final t in asked) t.id], ['c1', 'u1']);
      // Not read by the model yet: wait (it may still find a category).
      final waiting = withLabelOptions(
        [card('c1', source: TxnSource.rule)],
        [rapido],
        stored: const {},
        people: const [],
        now: now,
      ).single;
      expect(waiting.modelRead, isFalse);
      expect(quickLabelCandidates([waiting], now: now, modelInstalled: true), isEmpty);
    });

    test('the notification: at most three buttons, "Other…" last opening the category picker', () {
      for (final labels in [
        <QuickLabel>[],
        [rapido],
        [ola, uber, rapido, chai],
      ]) {
        final n = quickLabelNudge(card('c1').copyWith(labelOptions: labels), now: now);
        expect(n.actions.length, lessThanOrEqualTo(NudgeAction.maxActions));
        expect(n.actions.length, labels.take(2).length + 1);
        expect((n.actions.last.id, n.actions.last.label), (quickLabelOtherAction, 'Other…'));
        expect(n.actions.last.route?.toUri().toString(), 'money://txn/c1?section=category');
        expect(n.actions.take(n.actions.length - 1).every((a) => a.route == null), isTrue);
      }
      final n = quickLabelNudge(card('c1').copyWith(labelOptions: [ola, uber, rapido]), now: now);
      expect(n.title, '₹460 at Acme Store: what was it?');
      expect(n.body, 'Tap a label, or Other… for any category.');
      expect(n.route?.toUri().toString(), 'money://txn/c1', reason: 'a tap opens the sheet, all labels there');
      expect(n.kind.lockScreen, 'A payment to label', reason: 'the lock screen never shows the amount');
      expect(quickLabelNudge(card('c2', named: false), now: now).title, '₹460 paid: what was it?');
      // A person paid by IMPS or NEFT (no UPI) is paid "to", never "at".
      final imps = Txn(
        id: 'i1',
        at: now,
        title: 'Rekha Sharma',
        payee: 'REKHA SHARMA',
        amountMinor: 90000,
        category: Category.other,
        account: 'Testbank ••1234',
      );
      expect(isUpiPayment(imps), isFalse);
      expect(quickLabelNudge(imps, now: now).title, '₹900 to Rekha Sharma');
      // The action's route survives a wait for quiet hours (stored as JSON).
      final back = Nudge.fromJson(n.toJson())!;
      expect(back.actions, n.actions);
      // A button "Other…" never reaches the handler; if one did, it names no label.
      expect(labelOfAction(quickLabelOtherAction, [rapido, uber, ola]), isNull);
    });

    test('a label tapped on a card payment: that payment only (no UPI id to remember)', () async {
      final w = _Writes();
      final log = PaymentLabels(MemoryKeyValueStore());
      final t = card('c1');
      await applyLabel(w, log, t, chai, now: now);
      expect(w.payment, {'c1': Category.food});
      expect(w.payees, isEmpty, reason: '"Remember" keys a UPI id only');
      final r = (await log.of('c1'))!;
      expect((r.name, r.category, r.remembered), ('Chai stall', Category.food, null));
      expect(labelFor(record: r, amountMinor: t.amountMinor, paidAt: t.at)?.name, 'Chai stall');
    });
  });

  group('labelling one payment, and Undo', () {
    late _Writes w;
    late PaymentLabels log;
    // "Remember this UPI ID" keys the UPI id itself, not the name shown.
    final driver = upiPayeeFor('ramesh.kumar@okexample', credit: false)!;
    setUp(() {
      w = _Writes();
      log = PaymentLabels(MemoryKeyValueStore());
    });

    test('this payment only: its name and category; the UPI id is not remembered', () async {
      final t = pay('t1');
      await applyLabel(w, log, t, rapido, now: now);
      expect(w.payment, {'t1': Category.transport});
      expect(w.payees, isEmpty);
      final r = (await log.of('t1'))!;
      expect((r.name, r.category, r.categoryBefore, r.remembered), ('Rapido', Category.transport, null, null));
      expect(labelFor(record: r, amountMinor: t.amountMinor, paidAt: t.at, payee: driver)?.name, 'Rapido');
      await removeLabel(w, log, t);
      expect(w.payment, isEmpty);
      expect(await log.of('t1'), isNull);
    });

    test('labelling again (a double tap, a cut run, another label) keeps what was there before', () async {
      w.payment['t1'] = Category.food;
      final t = pay('t1');
      await applyLabel(w, log, t, rapido, now: now);
      await applyLabel(w, log, t, uber, now: now.add(const Duration(minutes: 1)));
      expect(w.payment['t1'], Category.transport);
      expect((await log.of('t1'))!.name, 'Uber');
      await removeLabel(w, log, t);
      expect(w.payment['t1'], Category.food, reason: 'back to how it was');
      await removeLabel(w, log, t);
      expect(w.payment['t1'], Category.food, reason: 'idempotent');
    });

    test('"Remember this UPI ID": the payee keeps the name and category; Undo forgets them', () async {
      final t = pay('t1');
      await applyLabel(w, log, t, chai, now: now);
      expect(w.payees[driver]?.displayName, 'Chai stall');
      expect(w.payees[driver]?.category, Category.food);
      // A later payment to that UPI id shows the label (remembered).
      final later = labelFor(record: null, amountMinor: 5000, paidAt: now, payee: driver, stored: w.payees[driver]);
      expect((later?.name, later?.remembered), ('Chai stall', true));
      await removeLabel(w, log, t);
      expect(w.payees[driver]?.displayName, isNull);
      expect(w.payees[driver]?.category, isNull);
    });

    test('forgetting a label remembered for the UPI id (no record of its own)', () async {
      w.payees[driver] = const PayeeChoices(category: Category.food, displayName: 'Chai stall');
      final t = pay('t2').labelledAs(TxnLabel('Chai stall', payee: driver, remembered: true));
      await removeLabel(w, log, t);
      expect(w.payees[driver]?.displayName, isNull);
    });

    test('a record is only for its payment: an id reused after a restore, a hand entry', () {
      final r = PaymentLabel(
        txnId: 't1',
        name: 'Rapido',
        category: Category.transport,
        at: now,
        paidAt: now.subtract(const Duration(hours: 1)),
        amountMinor: 14000,
      );
      expect(labelFor(record: r, amountMinor: 14000, paidAt: r.paidAt), isNotNull);
      expect(labelFor(record: r, amountMinor: 15000, paidAt: r.paidAt), isNull);
      expect(labelFor(record: r, amountMinor: 14000, paidAt: now), isNull);
      expect(labelFor(record: r, amountMinor: 14000, paidAt: r.paidAt, byHand: true), isNull);
      final again = PaymentLabel.fromJson('t1', r.toJson())!;
      expect((again.name, again.category, again.amountMinor, again.paidAt), (r.name, r.category, 14000, r.paidAt));
      expect(PaymentLabel.fromJson('t1', {'name': 'x'}), isNull);
    });

    test('a labelled payment is its label: title and payee for insights and Ask', () {
      final t = pay('t1').labelledAs(TxnLabel('Rapido', payee: driver));
      expect((t.title, t.payeeRef?.key, t.payee), ('Rapido', 'rapido', 'ramesh.kumar@okexample'));
      expect(driver.key, 'upi:ramesh.kumar@okexample');
      expect(upiPayeeFor('RAMESH K', credit: false), isNull, reason: 'no UPI id: this payment only');
      // Ask once never asks about a payee the owner labelled.
      expect(askCandidates([t], const {}, now: now), isEmpty);
    });
  });

  group('a label button (QuickLabelAnswers)', () {
    test('labels the payment; a label gone since, or a payment gone, is ignored', () async {
      final labelled = <(String?, String)>[];
      final txn = pay('t1');
      QuickLabelAnswers answers({PaymentLabel? record, DateTime? startedAt}) => QuickLabelAnswers(
        labels: () async => [rapido, uber],
        txnOf: (id) async => id == 't1' ? txn : null,
        recordOf: (_) async => record,
        label: (t, l) async => labelled.add((t.id, l.name)),
        startedAt: startedAt ?? now,
      );
      TappedAction tap(String tag, QuickLabel l, {DateTime? at}) =>
          TappedAction(key: 'k', kind: NudgeKind.quickLabel, tag: tag, action: quickLabelAction(l), at: at ?? now);
      await answers().apply(tap('label:t1', uber));
      await answers().apply(tap('label:t1', ola));
      await answers().apply(tap('label:t9', rapido));
      expect(labelled, [('t1', 'Uber')]);
      // Labelled in the app after the tap, before this run: the app wins.
      final later = PaymentLabel(
        txnId: 't1',
        name: 'Rapido',
        category: Category.transport,
        at: now.add(const Duration(minutes: 1)),
        paidAt: txn.at,
        amountMinor: txn.amountMinor,
      );
      await answers(record: later, startedAt: now.add(const Duration(minutes: 2))).apply(tap('label:t1', uber));
      expect(labelled, hasLength(1));
      // Labelled by an older tap of this run: the later tap still wins.
      await answers(
        record: later,
        startedAt: now,
      ).apply(tap('label:t1', uber, at: now.add(const Duration(minutes: 3))));
      expect(labelled, hasLength(2));
    });
  });

  group('Prefs.quickLabels', () {
    test('Rapido, Uber and Ola for transport by default; a round trip keeps order and Remember', () async {
      final prefs = Prefs(MemoryKeyValueStore());
      expect(await prefs.read(Prefs.quickLabels), [rapido, uber, ola]);
      await prefs.setQuickLabels([chai, ola]);
      expect(await prefs.read(Prefs.quickLabels), [chai, ola]);
      await prefs.setQuickLabels(const []);
      expect(await prefs.read(Prefs.quickLabels), isEmpty, reason: 'all deleted is not the defaults');
    });

    test('limits: eight at most, one per name (case aside), a name of 1-24 characters, a spending category', () async {
      final prefs = Prefs(MemoryKeyValueStore());
      final nine = [for (var i = 0; i < 9; i++) QuickLabel('Label $i', Category.food)];
      expect(() => prefs.setQuickLabels(nine), throwsArgumentError);
      expect(() => prefs.setQuickLabels([rapido, QuickLabel('RAPIDO', Category.food)]), throwsArgumentError);
      expect(() => QuickLabel('  ', Category.food), throwsArgumentError);
      expect(() => QuickLabel('x' * 25, Category.food), throwsArgumentError);
      expect(() => QuickLabel('Salary', Category.income), throwsArgumentError);
      expect(QuickLabel('  Chai   stall ', Category.food).name, 'Chai stall');
      // What cannot be read is skipped; extra and repeated ones dropped.
      expect(
        Prefs.quickLabels.decode(
          '{"v":[{"name":"Rapido","category":"transport"},{"name":"rapido","category":"food"},'
          '{"name":"Pay","category":"income"},{"name":"","category":"food"},{"category":"food"},'
          '{"name":"Uber","category":"nope"},{"name":"Tea","category":"food","remember":true}]}',
        ),
        [rapido, QuickLabel('Tea', Category.food, remember: true)],
      );
      expect(
        Prefs.quickLabels.decode('{"v":[${List.filled(10, '{"name":"A","category":"food"}').join(',')}]}'),
        hasLength(1),
      );
      final many = [for (var i = 0; i < 10; i++) '{"name":"L$i","category":"food"}'];
      expect(Prefs.quickLabels.decode('{"v":[${many.join(',')}]}'), hasLength(QuickLabel.max));
      expect(Prefs.quickLabels.decode('nonsense'), Prefs.quickLabels.defaultValue);
    });
  });
}
