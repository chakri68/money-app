// All payees and amounts in this file are synthetic test data.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/backup/backup_state.dart';
import 'package:money_app/app/insights.dart' show AnomalyReason, Cadence, MoneyFlow, UnusualRules;
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/jobs/saved_insights.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_actions.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/app/unusual_charges.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/preview/sample_source.dart';

/// Payee memory in memory: what "This is fine" writes.
class _Payees implements PayeeActions {
  final choices = <PayeeRef, PayeeChoices>{};

  @override
  Future<void> setFine(PayeeRef payee, AnomalyReason reason, {required bool fine, int? amountMinor}) async {
    final c = choices[payee] ?? PayeeChoices.none;
    choices[payee] = PayeeChoices(
      fine: fine ? {...c.fine, reason} : ({...c.fine}..remove(reason)),
      fineUpTo: {
        for (final e in c.fineUpTo.entries)
          if (e.key != reason) e.key: e.value,
        if (fine && amountMinor != null) reason: amountMinor,
      },
    );
  }

  @override
  Future<Undo> markUnusualFine(Txn txn) => throw UnimplementedError();
  @override
  Future<Undo> chooseCategory(PayeeRef payee, Category? category, {Txn? on}) => throw UnimplementedError();
  @override
  Future<void> setUsualAmount(PayeeRef payee, int? amountMinor) => throw UnimplementedError();
  @override
  Future<void> rename(PayeeRef payee, String? name) => throw UnimplementedError();
  @override
  Future<void> markAsked(PayeeRef payee) => throw UnimplementedError();
  @override
  Future<void> setNotSubscription(PayeeRef payee, {required bool not}) => throw UnimplementedError();
}

final now = DateTime(2026, 12, 15, 12);

Txn pay(
  String id,
  DateTime at,
  int amount,
  String title, {
  bool credit = false,
  bool transfer = false,
  TxnEntry? entry,
}) => Txn(
  id: id,
  at: at,
  title: title,
  amountMinor: amount,
  category: Category.shopping,
  credit: credit,
  transfer: transfer,
  entry: entry,
);

/// Four ₹200 payments to a grocer last month, at midday.
final grocer = [
  for (var i = 0; i < 4; i++) pay('g$i', DateTime(2026, 11, 1 + 7 * i, 12), 20000 + 1000 * i, 'Grocer'),
];

void main() {
  late MemoryKeyValueStore kv;
  late MemoryNudgeNotifier notifier;
  late NudgeCenter center;
  late UnusualLog log;
  var clock = now;

  setUp(() {
    clock = now;
    kv = MemoryKeyValueStore();
    notifier = MemoryNudgeNotifier();
    center = NudgeCenter(prefs: Prefs(kv), store: kv, notifier: notifier, jobs: MemoryJobScheduler(), now: () => clock);
    log = UnusualLog(kv);
  });

  Future<int> run(
    List<Txn> txns, {
    Map<PayeeRef, PayeeChoices> choices = const {},
    UnusualRules rules = const UnusualRules(),
    Map<String, int> priceSteps = const {},
  }) => UnusualAlerts(log: log, center: center).run(txns, choices, rules: rules, priceSteps: priceSteps, now: clock);

  group('which payments are scored', () {
    test('money paid in the last 48 hours, never received, a transfer (card bill) or entered by hand', () {
      final recent = now.subtract(const Duration(hours: 1));
      expect(unusualCandidate(pay('a', recent, 900000, 'Shop'), now), isTrue);
      expect(unusualCandidate(pay('a', recent, 900000, 'Shop', credit: true), now), isFalse);
      expect(unusualCandidate(pay('a', recent, 900000, 'Card bill', transfer: true), now), isFalse);
      // Cash entered by hand, and an entry merged with a message.
      expect(unusualCandidate(pay('a', recent, 900000, 'Cash', entry: const TxnEntry(id: 'manual:1')), now), isFalse);
      expect(unusualCandidate(Txn(at: recent, title: 'Sample', amountMinor: 1, category: Category.other), now), isFalse);
      expect(unusualCandidate(pay('a', now.subtract(const Duration(hours: 47, minutes: 59)), 1, 'Shop'), now), isTrue);
      expect(unusualCandidate(pay('a', now.subtract(unusualWindow), 1, 'Shop'), now), isFalse);
    });
  });

  group('alerts', () {
    test('a new payee over the minimum alerts once, with "This is fine" and "Open", redacted on the lock screen', () async {
      final txns = [...grocer, pay('n', now.subtract(const Duration(minutes: 5)), 1840000, 'New Merchant')];
      expect(await run(txns), 1);
      final shown = notifier.shown.single;
      expect(shown.kind, NudgeKind.unusual);
      expect(shown.title, '₹18,400 at New Merchant');
      expect(shown.body, 'New payee, more than ₹2,000.');
      expect(shown.route, 'money://txn/n');
      expect(shown.tag, 'unusual:n');
      expect(shown.actions.map((a) => (a.id, a.label)), [('fine', 'This is fine'), ('open', 'Open')]);
      // The lock screen shows the kind's line, never the amount or payee.
      final map = shown.toMap();
      expect(map['lockScreen'], 'Check a recent charge');
      expect(map['showDetails'], isFalse);
      expect('${map['lockScreen']}', isNot(contains('18,400')));

      final record = (await log.all())['n']!;
      expect(record.state, UnusualState.sent);
      expect(record.reasons, [AnomalyReason.newPayee]);
      for (final g in grocer) {
        expect((await log.all())[g.id], isNull, reason: 'older than 48 hours: never scored');
      }

      // Idempotent: run again, and again after more history arrives.
      clock = clock.add(const Duration(minutes: 30));
      expect(await run([...txns, pay('m', clock, 1840000, 'New Merchant')]), 0, reason: 'm has history now; n is scored');
      expect(notifier.shown, hasLength(1));
      expect((await log.all())['m']!.state, UnusualState.scored);
    });

    test('a renamed payee (a stored profile) is not new', () async {
      final t = pay('n', now.subtract(const Duration(minutes: 5)), 1840000, 'Renamed Shop');
      expect(await run([t], choices: {t.payeeRef!: const PayeeChoices(category: Category.shopping)}), 0);
      expect((await log.all())['n']!.state, UnusualState.scored);
    });

    test('far above usual, with the multiple and the usual in the words', () async {
      final t = pay('x', now.subtract(const Duration(hours: 1)), 150000, 'Grocer');
      expect(await run([...grocer, t]), 1);
      expect(notifier.shown.single.body, '6× the usual ₹215 there.');
      expect(notifier.shown.single.title, '₹1,500 at Grocer');
    });

    test('a subscription price rise is a price change (T10), not far above usual', () async {
      final plan = [for (var i = 0; i < 4; i++) pay('s$i', DateTime(2026, 8 + i, 15, 9), 14900, 'Stream Plus')];
      final rise = pay('r', now.subtract(const Duration(hours: 2)), 149900, 'Stream Plus');
      expect(await run([...plan, rise], priceSteps: {'r': 14900}), 1);
      expect(notifier.shown.single.body, 'Subscription price up from ₹149.');
    });

    test('price steps come from saved subscriptions only', () {
      SavedRecurrence r({bool subscription = true, bool changed = true, String? lastId = 'r', int? prev = 14900}) =>
          SavedRecurrence(
            payeeKey: 'stream plus',
            category: 'subscriptions',
            flow: MoneyFlow.spend,
            cadence: Cadence.monthly,
            currentMinor: 149900,
            previousMinor: prev,
            lastMinor: 149900,
            lastAt: now,
            lastId: lastId,
            nextAt: now,
            priceChanged: changed,
            spreadPercent: 0,
            mandate: false,
            lapsed: false,
            confidence: 80,
            count: 5,
            subscription: subscription,
          );
      expect(priceStepsOf([r()]), {'r': 14900});
      expect(priceStepsOf([r(subscription: false)]), isEmpty);
      expect(priceStepsOf([r(changed: false)]), isEmpty);
      expect(priceStepsOf([r(lastId: null)]), isEmpty);
      expect(priceStepsOf([r(prev: null)]), isEmpty);
    });

    test('a duplicate within 10 minutes; a night payment; a payee usually paid at night is not', () async {
      final a = pay('a', now.subtract(const Duration(minutes: 20)), 45000, 'Grocer');
      final b = pay('b', now.subtract(const Duration(minutes: 12)), 45000, 'Grocer');
      expect(await run([...grocer, a, b]), 1);
      expect(notifier.shown.single.tag, 'unusual:b');
      expect(notifier.shown.single.body, 'Same amount to them minutes before.');

      final night = pay('z', DateTime(2026, 12, 15, 3, 10), 90000, 'Grocer');
      expect(await run([...grocer, night]), 1);
      expect(notifier.shown.last.body, 'Paid at 03:10.');

      final bakery = [
        pay('k1', DateTime(2026, 11, 3, 2), 30000, 'Night Bakery'),
        pay('k2', DateTime(2026, 11, 10, 3), 30000, 'Night Bakery'),
        pay('k3', DateTime(2026, 12, 15, 2, 30), 60000, 'Night Bakery'),
      ];
      expect(await run(bakery), 0);
      // Odd-hour alerts off in Settings.
      expect(await run([...grocer, pay('y', DateTime(2026, 12, 15, 4), 90000, 'Grocer')], rules: const UnusualRules(oddHour: false)), 0);
    });

    test('a history import or a restore never floods: old payments are not scored, scored ones not again', () async {
      final imported = [
        for (var i = 0; i < 50; i++) pay('h$i', now.subtract(Duration(days: 3 + i)), 500000 + i, 'Shop $i'),
      ];
      expect(await run(imported), 0);
      expect(await log.all(), isEmpty);

      // A recent unusual payment alerted on the old phone; its record travels
      // with the backup (`alert:` is carried) and the restored phone stays quiet.
      final t = pay('n', now.subtract(const Duration(hours: 3)), 1840000, 'New Merchant');
      expect(await run([t]), 1);
      final backup = BackupScope.filter(kv.entries);
      expect(backup.keys, contains('alert:n'));
      final restored = MemoryKeyValueStore({...backup});
      final restoredNotifier = MemoryNudgeNotifier();
      final restoredCenter = NudgeCenter(
        prefs: Prefs(restored),
        store: restored,
        notifier: restoredNotifier,
        jobs: MemoryJobScheduler(),
        now: () => clock,
      );
      final n = await UnusualAlerts(log: UnusualLog(restored), center: restoredCenter).run(
        [t],
        const {},
        rules: const UnusualRules(),
        now: clock,
      );
      expect(n, 0);
      expect(restoredNotifier.shown, isEmpty);
    });

    test('a run cut after saving "sending" posts on resume, once', () async {
      final t = pay('n', now.subtract(const Duration(hours: 1)), 1840000, 'New Merchant');
      await log.save(
        UnusualRecord(
          txnId: 'n',
          state: UnusualState.sending,
          at: now,
          paidAt: t.at,
          amountMinor: t.amountMinor,
          reasons: const [AnomalyReason.newPayee],
          title: 'New Merchant',
          payeeKey: 'new merchant',
          newPayeeMinMinor: 200000,
        ),
      );
      expect(await run([t]), 1);
      expect(notifier.shown, hasLength(1));
      expect((await log.all())['n']!.state, UnusualState.sent);
      expect(await run([t]), 0);
      // Cut again between the post and "sent": NudgeCenter shows it once.
      await log.save((await log.all())['n']!.withState(UnusualState.sending));
      await run([t]);
      expect(notifier.shown, hasLength(1));
    });

    test('kind off: scored and recorded (the sheet shows it), nothing shown', () async {
      await Prefs(kv).write(Prefs.nudgeOn(NudgeKind.unusual), false);
      final t = pay('n', now.subtract(const Duration(hours: 1)), 1840000, 'New Merchant');
      await run([t]);
      expect(notifier.shown, isEmpty);
      expect((await log.all())['n']!.high, isTrue);
    });

    test('records are pruned after 35 days', () async {
      await log.save(
        UnusualRecord(txnId: 'old', state: UnusualState.scored, at: now.subtract(const Duration(days: 36)), paidAt: now, amountMinor: 1),
      );
      await kv.write('alert:junk', 'not json');
      await run(const []);
      expect(kv.entries.keys.where((k) => k.startsWith('alert:')), isEmpty);
    });

    test('settings give the rules', () async {
      final prefs = Prefs(kv);
      var rules = unusualRulesOf(await prefs.readAll());
      expect((rules.newPayeeMinMinor, rules.multiple, rules.oddHour), (200000, 3, true));
      await prefs.write(Prefs.alertNewPayeeMin, 500000);
      await prefs.write(Prefs.alertMultiple, 5);
      await prefs.write(Prefs.alertOddHour, false);
      rules = unusualRulesOf(await prefs.readAll());
      expect((rules.newPayeeMinMinor, rules.multiple, rules.oddHour), (500000, 5, false));
      await kv.write(Prefs.alertMultiple.key, '{"v": 99}');
      expect((await prefs.read(Prefs.alertMultiple)), 3, reason: 'out of range reads as the default');
    });
  });

  group('This is fine', () {
    test('per reason: an amount reason covers up to the amount, the others the payee; Undo puts it back', () async {
      final payees = _Payees();
      final t = pay('x', now.subtract(const Duration(hours: 1)), 150000, 'Grocer');
      final ref = t.payeeRef!;
      await run([...grocer, t]);
      final record = (await log.all())['x']!;
      expect(unusualMarkOf(record, null)!.label, 'Unusual: far above usual');

      await acceptUnusual(payees, ref, record.reasons, record.amountMinor);
      expect(payees.choices[ref]!.fineUpTo, {AnomalyReason.farAboveUsual: 150000});
      expect(unusualMarkOf(record, payees.choices[ref]), isNull);
      // A larger one alerts again; the same one does not.
      clock = clock.add(const Duration(days: 1));
      final same = pay('y', clock.subtract(const Duration(minutes: 1)), 150000, 'Grocer');
      final larger = pay('z', clock, 150001, 'Grocer');
      expect(await run([...grocer, same], choices: payees.choices), 0);
      expect(await run([...grocer, larger], choices: payees.choices), 1);

      await restoreUnusual(payees, ref, record.reasons, PayeeChoices.none);
      expect(payees.choices[ref]!.fine, isEmpty);
      expect(unusualMarkOf(record, payees.choices[ref])!.reasons, [AnomalyReason.farAboveUsual]);

      // Odd hour: the payee is allowed at night; no amount kept.
      final night = pay('o', DateTime(2026, 12, 16, 3), 90000, 'Grocer');
      await acceptUnusual(payees, ref, [AnomalyReason.oddHour], night.amountMinor);
      expect(payees.choices[ref]!.fine, {AnomalyReason.oddHour});
      expect(payees.choices[ref]!.fineUpTo, isEmpty);
      expect(await run([...grocer, night], choices: payees.choices), 0);
    });

    test('from the notification: the tap goes through the inbox and the nudge actions job', () async {
      final payees = _Payees();
      final t = pay('n', now.subtract(const Duration(minutes: 5)), 1840000, 'New Merchant');
      await run([t]);
      final inbox = NudgeActionInbox(kv);
      await inbox.add(NudgeKind.unusual, 'unusual:n', unusualFineAction, clock);
      final applied = await applyNudgeActions(
        inbox,
        center: center,
        handlers: {NudgeKind.unusual: UnusualFineAnswers(payees, log)},
        now: clock,
      );
      expect(applied, 1);
      expect(payees.choices[t.payeeRef!]!.fine, {AnomalyReason.newPayee});
      expect(notifier.cancelled, [NudgeCenter.notificationId(NudgeKind.unusual, 'unusual:n')]);
      expect((await inbox.pending()).taps, isEmpty);
      // Another button id or tag is ignored (and deleted).
      await inbox.add(NudgeKind.unusual, 'other:n', unusualFineAction, clock);
      await inbox.add(NudgeKind.unusual, 'unusual:n', 'nope', clock, n: 1);
      await applyNudgeActions(inbox, center: center, handlers: {NudgeKind.unusual: UnusualFineAnswers(_Payees(), log)}, now: clock);
      expect((await inbox.pending()).taps, isEmpty);
    });

    test('in the preview: the sheet mark goes and Undo brings it back', () async {
      final source = SampleMoneySource();
      Txn amazon(MoneySnapshot s) => s.txns.firstWhere((t) => t.id == 'sample-8');
      var s = await source.load();
      expect(amazon(s).unusual!.label, 'Unusual: new payee');
      expect(amazon(s).unusual!.lines, ['New payee, more than ₹2,000']);
      final undo = await source.markUnusualFine(amazon(s));
      s = await source.load();
      expect(amazon(s).unusual, isNull);
      await undo();
      s = await source.load();
      expect(amazon(s).unusual, isNotNull);
    });
  });

  testWidgets('the sheet shows the mark; "This is fine" takes it away, Undo brings it back', (t) async {
    t.view.physicalSize = const Size(412 * 2, 900 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final source = SampleMoneySource();
    final s = await t.runAsync(source.load);
    final amazon = s!.txns.firstWhere((x) => x.id == 'sample-8');
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTxnSheet(context, amazon, payees: source, payeeMemory: s.payees),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Unusual: new payee'), findsOneWidget);
    expect(find.text('New payee, more than ₹2,000'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('txn-unusual-fine')));
    await t.pumpAndSettle();
    expect(find.text('Marked as fine'), findsOneWidget);
    expect(find.text('Amazon is a known payee now.'), findsOneWidget);
    expect((await t.runAsync(source.load))!.txns.firstWhere((x) => x.id == 'sample-8').unusual, isNull);
    await t.tap(find.byKey(const ValueKey('txn-unusual-undo')));
    await t.pumpAndSettle();
    expect(find.text('Unusual: new payee'), findsOneWidget);
    expect((await t.runAsync(source.load))!.txns.firstWhere((x) => x.id == 'sample-8').unusual, isNotNull);
  });

  testWidgets('without payee memory to write to, the mark shows without the button', (t) async {
    final s = await t.runAsync(SampleMoneySource().load);
    final amazon = s!.txns.firstWhere((x) => x.id == 'sample-8');
    await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), home: Scaffold(body: UnusualCard(amazon.unusual!))));
    expect(find.text('Unusual: new payee'), findsOneWidget);
    expect(find.text('This is fine'), findsNothing);
  });

  test('records round-trip through JSON', () {
    final r = UnusualRecord(
      txnId: 't',
      state: UnusualState.sent,
      at: now,
      paidAt: now,
      amountMinor: 123,
      reasons: const [AnomalyReason.priceChange, AnomalyReason.oddHour],
      title: 'Shop',
      payeeKey: 'shop',
      payeeRaw: 'shop@okbank',
      usualMinor: 50,
      previousMinor: 60,
      newPayeeMinMinor: 70,
    );
    final back = UnusualRecord.fromJson('t', jsonDecode(jsonEncode(r.toJson())))!;
    expect(back.toJson(), r.toJson());
    expect(back.payee, PayeeRef.named('shop', credit: false));
    expect(UnusualRecord.fromJson('t', {'s': 'nope'}), isNull);
  });
}
