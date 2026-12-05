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
    bool ok(Txn t, {PayeeChoices? stored, List<PersonHandles> people = const []}) => quickLabelable(t, stored, people);

    test("a UPI payment to a person's id, or a masked one, read from a message", () {
      expect(ok(pay('t1')), isTrue);
      expect(ok(pay('t2', payee: 'UPI/P2A/123456/RAMESH K')), isTrue, reason: 'the word UPI in a narration');
      expect(ok(pay('t3', payee: '9876543210@ybl', title: 'UPI ••3210')), isTrue);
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

    test('never a payee with a stored name or category (the UPI id remembered)', () {
      expect(ok(pay('t1'), stored: const PayeeChoices(category: Category.transport)), isFalse);
      expect(ok(pay('t1'), stored: const PayeeChoices(displayName: 'Rapido')), isFalse);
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

    test('within 24 hours, newest first; never an older payment', () {
      expect(ids([pay('old', minutes: 25 * 60), pay('a', minutes: 90), pay('b', minutes: 70)]), ['b', 'a']);
    });

    test('only once its reading settled: the model read it, no model, or an hour passed', () {
      final waiting = pay('w', source: TxnSource.parser, verified: false, minutes: 20);
      expect(ids([waiting]), isEmpty);
      expect(ids([waiting], model: false), ['w']);
      expect(ids([pay('w', source: TxnSource.parser, verified: false, minutes: 61)]), ['w']);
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

    test('the notification has the first three; its tag, route and lock-screen kind', () {
      final t = pay('sms-7').copyWith(labelOptions: [ola, uber, rapido, chai]);
      final n = quickLabelNudge(t, now: now);
      expect(n.kind, NudgeKind.quickLabel);
      expect(n.title, '₹140 to Ramesh Kumar');
      expect(n.tag, 'label:sms-7');
      expect(n.route?.toUri().toString(), 'money://txn/sms-7');
      expect([for (final a in n.actions) a.label], ['Ola', 'Uber', 'Rapido']);
      expect(labelOfAction(n.actions.first.id, [rapido, uber, ola]), ola, reason: 'reordered since: still Ola');
      expect(labelOfAction(n.actions.first.id, [rapido, uber]), isNull, reason: 'deleted since');
      expect(quickLabelAction(QuickLabel('OLA', Category.food)), quickLabelAction(ola), reason: 'case aside');
    });
  });

  group('labelling one payment, and Undo', () {
    late _Writes w;
    late PaymentLabels log;
    final driver = PayeeRef.named('Ramesh Kumar', credit: false, raw: 'ramesh.kumar@okexample')!;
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
