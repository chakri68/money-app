// All questions, payees and amounts in this file are synthetic test data.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/ask.dart';
import 'package:money_app/app/backup/backup_state.dart';
import 'package:money_app/app/insights.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/route_opener.dart';
import 'package:money_app/app/routes.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/capture/ask_job.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/features/ask/ask_sheet.dart';
import 'package:money_app/features/overview/overview_page.dart';
import 'package:money_app/preview/sample_ask.dart';
import 'package:money_app/preview/sample_snapshot.dart';
import 'package:money_app/preview/sample_source.dart';
import 'package:money_ingestion/money_ingestion.dart' show askSystemPrompt;
import 'package:money_storage/money_storage.dart' show LedgerStore;

import 'ledger_snapshot_test.dart' show message, reading;

/// A model that answers with [reply] and counts its starts.
class _Model implements AskModel {
  var installed = true;
  var free = true;
  var starts = 0;
  var isRunning = false;

  @override
  Future<bool> available() async => installed;

  @override
  Future<bool> start() async {
    starts++;
    return free;
  }

  @override
  Future<bool> running() async => isRunning;
}

class _Throwing extends _Model {
  @override
  Future<bool> start() => throw StateError('no job system');
}

/// The capture channel's store in memory; [cancelled] says the job stopped.
class _Api extends CaptureApi {
  final kv = MemoryKeyValueStore({Prefs.trackFrom.key: Prefs.trackFrom.encode(DateTime(2026, 8))!});
  var cancelled = false;

  @override
  Future<Map<String, String>> aiGet(String prefix) => kv.read(prefix);
  @override
  Future<void> aiPut(String key, String json) => kv.write(key, json);
  @override
  Future<bool> aiUpdate(String key, String? expected, String json) => kv.update(key, expected, json);
  @override
  Future<void> aiDelete(String key) => kv.delete(key);
  @override
  Future<bool> jobCancelled() async => cancelled;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final data = sampleSnapshot();
  final vocab = askVocabularyOf(data);
  final now = data.asOf;

  group('vocabulary from the screens\' payments', () {
    test('payees by frequency with their raw counterparty as an alias; categories with other words', () {
      final swiggy = vocab.payees.firstWhere((p) => p.name == 'Swiggy');
      expect(swiggy.aliases, contains('swiggy.food@mybank'));
      expect(matchName('swiggy.food@mybank', vocab.payees), isA<NameFound>());
      final counts = [for (final p in vocab.payees) data.txns.where((t) => t.payeeRef?.key == p.key).length];
      expect(counts, [...counts]..sort((a, b) => b - a));
      expect(vocab.category('transport')!.aliases, contains('cabs'));
      expect(vocab.categories, hasLength(Category.values.length));
    });

    test("a group's payments are only the owner's ledger payments, never members' entries", () {
      for (final g in vocab.groups) {
        expect(g.ids.where((id) => id.startsWith('entry:')), isEmpty);
      }
    });
  });

  group('answers', () {
    AskAnswer ask(Map<String, Object?> json) =>
        answerAsk(resolveAsk(QuerySpec.read(json).spec!, vocab, now: now) as AskQuery, paymentsOf(data.txns));

    test("this month's spent is the Overview's figure over the same payments", () {
      final payments = paymentsOf(data.txns);
      expect(ask({'period': 'this_month'}).value, monthToDate(payments, now: now).spentMinor);
      expect(
        ask({
          'categories': ['food'],
        }).value,
        data.spendByCategory[Category.food],
      );
    });

    test('transfers are never spent or received', () {
      final transfers = data.txns.where((t) => t.transfer).toList();
      expect(transfers, isNotEmpty, reason: 'the sample has a card bill payment');
      final spent = ask({
        'measure': 'list',
        'period': {'last_days': 365},
      });
      final received = ask({
        'measure': 'list',
        'direction': 'in',
        'period': {'last_days': 365},
      });
      final ids = {
        for (final p in [...spent.payments, ...received.payments]) p.id,
      };
      for (final (i, t) in data.txns.indexed) {
        if (t.transfer) expect(ids, isNot(contains(t.id ?? 'sample:$i')));
      }
    });
  });

  group('runs and the service', () {
    late MemoryKeyValueStore kv;
    late _Model model;
    late AskService service;
    setUp(() {
      kv = MemoryKeyValueStore();
      model = _Model();
      service = AskService(store: kv, model: model, clock: () => now);
    });

    test('a run round-trips; anything else reads as none', () {
      final run = AskRun.waiting(
        'Food last month',
        now,
      ).answered(const QuerySpec(categories: ['food']), AskReader.model);
      expect(AskRun.fromJson(jsonDecode(jsonEncode(run.toJson()))), run);
      expect(
        AskRun.fromJson({'id': 1, 'q': 'x', 'at': 0, 'status': 'answered'}),
        isNull,
        reason: 'answered with no spec',
      );
      expect(
        AskRun.fromJson({
          'id': 1,
          'q': 'x',
          'at': 0,
          'status': 'answered',
          'spec': {'measure': 'sum'},
        }),
        isNull,
      );
      expect(AskRun.fromJson('nope'), isNull);
    });

    test('with a model: the question waits for its job, saved and remembered', () async {
      final run = await service.ask('  Swiggy   this month ', vocab);
      expect(run.status, AskStatus.waiting);
      expect(run.question, 'Swiggy this month');
      expect(model.starts, 1);
      expect((await service.last())!.id, run.id);
      expect(await service.recent(), ['Swiggy this month']);
    });

    test('no model: the rules answer at once and say so', () async {
      model.installed = false;
      final run = await service.ask('food last month', vocab);
      expect((run.status, run.reader, run.note), (AskStatus.answered, AskReader.rules, AskNote.noModel));
      expect(run.spec, const QuerySpec(period: NamedSpec(NamedPeriod.lastMonth), categories: ['food']));
      expect(model.starts, 0);
      final none = await AskService(store: kv, clock: () => now).ask('spent today', vocab);
      expect(none.note, AskNote.noModel, reason: 'the core build has no model at all');
    });

    test('the model busy (a read holds the engine): the rules answer, or "busy" when they cannot', () async {
      model.free = false;
      final run = await service.ask('Uber this week', vocab);
      expect((run.status, run.reader, run.note), (AskStatus.answered, AskReader.rules, AskNote.modelBusy));
      final busy = await service.ask('???', vocab);
      expect(busy.status, AskStatus.busy);
    });

    test('a job that cannot start (no job system) is like no model', () async {
      final run = await AskService(store: kv, model: _Throwing(), clock: () => now).ask('food today', vocab);
      expect((run.reader, run.note), (AskReader.rules, AskNote.noModel));
    });

    test("the job's body: a usable answer is the model's; an unusable one goes to the rules", () async {
      final waiting = AskRun.waiting('food last month', now);
      String? sentSystem;
      String? sent;
      final good = await answerQuestion(
        waiting,
        vocab,
        now: now,
        propose: (s, m) async {
          sentSystem = s;
          sent = m;
          return '```json\n{"measure":"spent","period":"last_month","categories":["food"],}\n```';
        },
      );
      expect(sentSystem, askSystemPrompt);
      expect(sent, contains('Q: food last month'));
      expect(sent, contains('Swiggy'));
      expect(good.reader, AskReader.model);
      expect(good.spec!.categories, ['food']);
      for (final raw in ['I think about ₹4,000', '{"measure":"sum"}', '{"period":"next_year"}']) {
        final bad = await answerQuestion(waiting, vocab, now: now, propose: (_, _) async => raw);
        expect((bad.reader, bad.note), (AskReader.rules, AskNote.modelUnusable), reason: raw);
        expect(bad.spec!.categories, ['food']);
      }
      final failed = await answerQuestion(waiting, vocab, now: now, propose: (_, _) => throw StateError('engine'));
      expect(failed.note, AskNote.modelUnusable);
    });

    test('a newer question wins over a late answer to an older one', () async {
      final first = await service.ask('food this month', vocab);
      final second = await service.ask('Uber this month', vocab);
      expect(await service.log.replace(first, first.answered(const QuerySpec(), AskReader.model)), isFalse);
      expect((await service.last())!.id, second.id);
      expect(await service.log.replace(second, second.answered(const QuerySpec(), AskReader.model)), isTrue);
    });

    test('a waiting question whose job was cut starts again when the sheet opens', () async {
      await service.ask('food this month', vocab);
      expect(model.starts, 1);
      model.isRunning = true;
      await service.resume(vocab);
      expect(model.starts, 1, reason: 'still running');
      model.isRunning = false;
      await service.resume(vocab);
      expect(model.starts, 2);
    });

    test('recent questions: newest first, once each, at most 20', () async {
      model.installed = false;
      for (var i = 0; i < 25; i++) {
        await service.ask('question $i', vocab);
      }
      await service.ask('QUESTION 24', vocab);
      final recent = await service.recent();
      expect(recent, hasLength(AskLog.keep));
      expect(recent.first, 'QUESTION 24');
      expect(recent.where((q) => q.toLowerCase() == 'question 24'), hasLength(1));
    });

    test('questions stay on the phone: not in a backup', () {
      expect(BackupScope.includes(AskLog.runKey), isFalse);
      expect(BackupScope.includes(AskLog.recentKey), isFalse);
      expect(BackupScope.deviceOnly, contains('ask:'));
    });
  });

  group('the job on the phone', () {
    late LedgerStore store;
    late _Api api;
    setUp(() async {
      store = LedgerStore.open(NativeDatabase.memory());
      final o = reading(amount: 45000, at: DateTime(2026, 11, 5, 10), payee: 'Acme Foods');
      await store.record(message('sms:1', o), o);
      api = _Api();
    });
    tearDown(() => store.close());

    Future<void> run({required Future<String> Function(String, String) propose, bool ready = true}) => runQuestionJob(
      api,
      ledger: store,
      clock: () => DateTime(2026, 12, 4, 10),
      modelReady: () async => ready,
      propose: propose,
    );

    test('cut while the model reads: nothing saved; the next run answers', () async {
      final log = AskLog(api.kv);
      await log.save(AskRun.waiting('Acme Foods last month', DateTime(2026, 12, 4, 10)));
      String? message;
      api.cancelled = true;
      await run(
        propose: (_, m) async {
          message = m;
          return '{"payees":["Acme Foods"],"period":"last_month"}';
        },
      );
      expect(message, contains('Acme Foods'), reason: 'payees from the ledger');
      expect((await log.current())!.status, AskStatus.waiting);
      api.cancelled = false;
      await run(propose: (_, _) async => '{"payees":["Acme Foods"],"period":"last_month"}');
      final done = (await log.current())!;
      expect((done.status, done.reader), (AskStatus.answered, AskReader.model));
      expect(done.spec!.payees, ['Acme Foods']);
    });

    test('no model (removed meanwhile): the rules; nothing waiting: nothing done', () async {
      final log = AskLog(api.kv);
      await log.save(AskRun.waiting('Acme Foods last month', DateTime(2026, 12, 4, 10)));
      var asked = 0;
      await run(ready: false, propose: (_, _) async => '${asked++}');
      expect(asked, 0);
      expect((await log.current())!.note, AskNote.noModel);
      await run(propose: (_, _) async => '${asked++}');
      expect(asked, 0, reason: 'already answered');
    });
  });

  group('self-test cases (synthetic, run on the phone later)', () {
    final cases = [
      for (final l in File('assets/ask_selftest.jsonl').readAsLinesSync())
        if (l.trim().isNotEmpty) AskCase.fromJson(jsonDecode(l)),
    ];

    test('six readable cases; the expected answer scores right', () {
      expect(cases, hasLength(6));
      for (final c in cases) {
        expect(c, isNotNull);
        expect(c!.score(jsonEncode(c.expected.toJson())), AskCaseOutcome.right, reason: c.id);
        expect(c.score('no idea'), AskCaseOutcome.unusable);
        expect(c.score('{"measure":"count","period":"today"}'), AskCaseOutcome.wrong);
        expect(c.message, contains('Acme Foods'));
      }
    });

    test('names are compared after resolving (case and spacing aside)', () {
      final c = cases.first!;
      expect(c.score('{"measure":"spent","period":"last_month","payees":["acme  FOODS"]}'), AskCaseOutcome.right);
    });
  });

  group('the sheet', () {
    late MemoryKeyValueStore kv;
    late _Model model;
    late AskService service;
    late MoneyModel money;

    setUp(() {
      kv = MemoryKeyValueStore(sampleAskRuns('ask', now));
      model = _Model();
      service = AskService(store: kv, model: model, clock: () => now);
    });

    /// A model over the sample payments, loaded (outside the fake clock).
    Future<void> load(WidgetTester t) async {
      money = MoneyModel(SampleMoneySource());
      addTearDown(money.dispose);
      await t.runAsync(money.refresh);
    }

    Future<void> open(WidgetTester t, {Brightness brightness = Brightness.dark}) async {
      t.view.physicalSize = const Size(412 * 2, 1800 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await load(t);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: Scaffold(
            body: AskSheet(money: money, ask: service, openPayment: (_, _) async {}),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    String figure(WidgetTester t) => (t.widget<Text>(
      find.descendant(of: find.byKey(const ValueKey('ask-figure')), matching: find.byType(Text)).first,
    )).data!;

    testWidgets('the answer with its chips; changing one answers again without the model', (t) async {
      await open(t);
      final food = data.spendByCategory[Category.food]!;
      expect(figure(t), formatInrWhole(food));
      expect(find.byKey(const ValueKey('ask-chip-category')), findsOneWidget);
      expect(find.text('Nov 2026'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('ask-chip-period')));
      await t.pumpAndSettle();
      // Last month (October, the sample's "now" being 24 November).
      await t.tap(find.byKey(const ValueKey('ask-pick-Oct 2026')));
      await t.pumpAndSettle();
      final oct = evaluate(
        SpendQuery(period: Period.month(DateTime(2026, 10)), categories: {'food'}),
        paymentsOf(data.txns),
      ).all.totalMinor;
      expect(figure(t), formatInrWhole(oct));
      expect(find.text('Oct 2026'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('ask-chip-category')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('ask-pick-Any category')));
      await t.pumpAndSettle();
      expect(find.text('Any category'), findsOneWidget);
      expect(model.starts, 0, reason: 'chips never ask the model');
      final saved = (await service.last())!;
      expect((saved.reader, saved.spec!.period), (AskReader.edited, const NamedSpec(NamedPeriod.lastMonth)));
      expect(saved.spec!.categories, isEmpty);
    });

    testWidgets('an unknown payee is asked back; "did you mean" answers', (t) async {
      kv.entries.addAll(sampleAskRuns('askunknown', now));
      await open(t, brightness: Brightness.light);
      expect(find.text('I don\'t know the payee “Swigy”'), findsOneWidget);
      expect(find.byKey(const ValueKey('ask-figure')), findsNothing, reason: 'nothing is answered for an unknown name');
      await t.tap(find.byKey(const ValueKey('ask-mean-Swiggy')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('ask-answer')), findsOneWidget);
      expect(find.text('Swiggy'), findsWidgets);
      expect(model.starts, 0);
    });

    testWidgets('no answer yet: suggestions from the payments; tapping one asks it', (t) async {
      kv.entries.remove(AskLog.runKey);
      model.installed = false;
      await open(t);
      expect(find.text('Try'), findsOneWidget);
      expect(find.text('Spent last month'), findsOneWidget);
      await t.tap(find.text('Spent last month'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('ask-answer')), findsOneWidget);
      expect(find.byKey(const ValueKey('ask-read-by')), findsOneWidget);
      expect(find.textContaining('no local model'), findsOneWidget);
    });

    testWidgets('waiting for the model: says so; the job ending shows the answer', (t) async {
      kv.entries.remove(AskLog.runKey);
      await open(t);
      await t.enterText(find.byKey(const ValueKey('ask-field')), 'food this month');
      await t.tap(find.byKey(const ValueKey('ask-send')));
      // A spinner: pump, never settle.
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const ValueKey('ask-waiting')), findsOneWidget);
      // The job saves the model's answer and ends.
      final run = (await service.last())!;
      await service.log.replace(run, run.answered(const QuerySpec(categories: ['food']), AskReader.model));
      service.changed();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('ask-answer')), findsOneWidget);
    });

    testWidgets('money://ask opens the sheet; the Overview card opens it too', (t) async {
      t.view.physicalSize = const Size(412 * 2, 1800 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await load(t);
      final source = SampleMoneySource();
      final opener = RouteOpener(
        money: money,
        details: source,
        decisions: source,
        splits: source,
        entries: source,
        payees: source,
        ask: service,
        openSettings: (_, {section}) {},
      );
      var asked = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => OverviewPage(
                data: money.snapshot!,
                onAsk: () {
                  asked++;
                  opener(context, AppRoute.parse(Uri.parse('money://ask'))!);
                },
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('overview-ask')));
      await t.tap(find.byKey(const ValueKey('overview-ask')));
      await t.pumpAndSettle();
      expect(asked, 1);
      expect(find.byType(AskSheet), findsOneWidget);
    });
  });
}

String formatInrWhole(int minor) => askRupees(minor);
