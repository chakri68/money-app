// All messages and observations in this file are synthetic test data, not real messages.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/surfaces.dart';
import 'package:money_app/app/review_actions.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/app/txn_detail.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/features/review/review_page.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import 'ledger_snapshot_test.dart' show message, now, reading;
import 'review_settle_test.dart' show reviewLedger;

class _Api extends CaptureApi {
  _Api({this.model = false});
  final bool model;
  final kv = <String, String>{Prefs.trackFrom.key: Prefs.trackFrom.encode(DateTime(2026, 12))!};
  final asked = <List<int>>[];

  @override
  Future<List<QueuedMessage>> messages(List<int> ids) async {
    asked.add(ids);
    return [
      for (final id in ids)
        if (id == 21)
          QueuedMessage(id: id, sentAt: DateTime(2026, 12, 14, 11), sender: 'XX-TESTBK', body: 'Synthetic 21'),
    ];
  }

  @override
  Future<List<LlmModel>> llmModels() async => [
    if (model) LlmModel.fromMap({'name': 'm', 'bytes': 1, 'active': true, 'loaded': false}),
  ];

  @override
  Future<CaptureStatus> capabilities() async => const CaptureStatus(supported: true);

  @override
  Future<Map<String, String>> aiGet(String prefix) async => {
    for (final e in kv.entries)
      if (e.key.startsWith(prefix)) e.key: e.value,
  };

  @override
  Future<void> aiPut(String key, String json) async => kv[key] = json;
}

Observation held(
  String reason, {
  int? amount = 30000,
  Direction? direction = Direction.debit,
  bool? checked,
  String parser = 'ai:g',
  required DateTime at,
}) => Observation(
  status: ObservationStatus.needsReview,
  parser: parser,
  amountMinor: amount,
  direction: direction,
  counterparty: 'Held shop',
  reason: reason,
  amountChecked: checked,
  occurredAt: at,
  institutionId: 'hdfc',
  source: MessageSource.sms,
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  setUp(() async {
    store = await reviewLedger();
    Future<void> rec(String id, Observation o) => store.record(message(id, o), o);
    // Kind disputed, amount checked: near the two ₹300 rides.
    await rec('sms:21', held('model says failed, text does not', checked: true, at: DateTime(2026, 12, 14, 11)));
    // The model's amount is not in the text.
    await rec('sms:22', held('model amount disagrees with text', amount: 990000, at: DateTime(2026, 12, 13, 9)));
    // The basic parser saw several amounts; the model has not read it.
    await rec(
      'sms:23',
      held('multiple amounts', amount: 124000, parser: genericParserId, at: DateTime(2026, 12, 12, 9)),
    );
    // Before the track-from date.
    await rec('sms:24', held('direction unclear', direction: null, checked: true, at: DateTime(2026, 11, 20)));
  });
  tearDown(() => store.close());

  Future<List<ReviewItem>> heldItems(LedgerMoneySource s) async =>
      (await s.load()).review.where((r) => r.id!.startsWith('sms:2') && r.id != 'sms:2').toList();

  test('held readings are review items: reason, checked amount only, candidates, tracked range', () async {
    final items = await heldItems(LedgerMoneySource(_Api(), now: () => now, ledger: store));
    expect([for (final i in items) i.id], ['sms:21', 'sms:22', 'sms:23']);
    final [disputed, unchecked, several] = items;
    expect(disputed.kind, ReviewKind.check);
    expect(disputed.title, 'The model and the text disagree');
    expect(disputed.detail, contains('The model says it failed'));
    expect(disputed.amountMinor, 30000);
    expect(disputed.canPost, isTrue);
    expect([for (final c in disputed.candidates) c.title], ['Uber', 'Ola']);
    expect(unchecked.title, 'Amount not confirmed');
    expect(unchecked.amountMinor, isNull);
    expect(unchecked.canPost, isFalse);
    expect(unchecked.candidates, isEmpty);
    expect(several.title, 'Several amounts');
    expect(several.kind, ReviewKind.check, reason: 'no model installed: always shown as a check item');
  });

  test('with a model installed, parser holds it has not read wait for it (not counted)', () async {
    final s = await LedgerMoneySource(_Api(model: true), now: () => now, ledger: store).load();
    final several = s.review.firstWhere((r) => r.id == 'sms:23');
    expect(several.kind, ReviewKind.waiting);
    expect(s.review.where(toCheck).map((r) => r.id), isNot(contains('sms:23')));
    expect(s.review.firstWhere((r) => r.id == 'sms:21').kind, ReviewKind.check, reason: 'the model read it');
  });

  test('amount-less "not a completed" parser holds are held back, not counted, with or without a model', () async {
    // A reminder the basic parser saw no amount in; another with an amount.
    await store.record(
      message(
        'sms:25',
        held(
          'not a completed transaction (reminder)',
          amount: null,
          direction: null,
          parser: genericParserId,
          at: DateTime(2026, 12, 15, 9),
        ),
      ),
      held(
        'not a completed transaction (reminder)',
        amount: null,
        direction: null,
        parser: genericParserId,
        at: DateTime(2026, 12, 15, 9),
      ),
    );
    final withAmount = held(
      'not a completed transaction (failed)',
      parser: genericParserId,
      at: DateTime(2026, 12, 15, 10),
    );
    await store.record(message('sms:26', withAmount), withAmount);
    for (final model in [false, true]) {
      final s = await LedgerMoneySource(
        _Api(model: model),
        now: () => now,
        ledger: store,
      ).load();
      final reminder = s.review.firstWhere((r) => r.id == 'sms:25');
      expect(reminder.kind, ReviewKind.held, reason: 'model: $model');
      expect(reminder.title, 'Maybe not completed');
      expect(s.review.where(toCheck).map((r) => r.id), isNot(contains('sms:25')));
      expect(s.review.firstWhere((r) => r.id == 'sms:26').kind, model ? ReviewKind.waiting : ReviewKind.check);
    }
  });

  test("It's a payment posts only a checked amount; Not a payment is settled; a parsed re-read keeps both", () async {
    final source = LedgerMoneySource(_Api(), now: () => now, ledger: store);
    await source.settle('sms:21', const Settlement.payment());
    await source.settle('sms:22', const Settlement.payment());
    var s = await source.load();
    expect(s.txns.where((t) => t.title == 'Held shop').map((t) => t.amountMinor), [30000]);
    expect(s.txns.map((t) => t.amountMinor), isNot(contains(990000)));
    final back = s.review.firstWhere((r) => r.id == 'sms:22');
    expect((back.title, back.decided, back.canPost), ('Amount not confirmed', true, false));

    await source.settle('sms:23', const Settlement.notPayment());
    s = await source.load();
    expect(s.review.map((r) => r.id), isNot(contains('sms:23')));
    expect(s.settled.map((i) => i.id), ['sms:23']);

    // The model reads both again as clean payments: the decisions stand.
    final clean21 = reading(amount: 30000, at: DateTime(2026, 12, 14, 11), payee: 'Held shop', parser: 'ai:h');
    await store.record(message('sms:21', clean21), clean21);
    final clean23 = reading(amount: 124000, at: DateTime(2026, 12, 12, 9), payee: 'Held shop', parser: 'ai:h');
    await store.record(message('sms:23', clean23), clean23);
    s = await source.load();
    expect(s.txns.where((t) => t.title == 'Held shop').map((t) => t.amountMinor), [30000]);
    expect(s.settled.map((i) => i.id), ['sms:23']);
  });

  test('Show message reads one stored message by id (saved state), with its reading as fallback', () async {
    final api = _Api();
    final source = LedgerMoneySource(api, now: () => now, ledger: store);
    final m = (await source.message('sms:21'))!;
    expect((m.sender, m.body, m.reader, m.kind), ('XX-TESTBK', 'Synthetic 21', TxnSource.ai, MessageKind.sms));
    expect(api.asked, [
      [21],
    ]);
    final gone = (await source.message('sms:22'))!;
    expect(gone.body, isNull);
    expect(gone.at, DateTime(2026, 12, 13, 9));
    expect(await source.message('sms:999'), isNull);
  });

  test('a checked amount with no direction cannot post; settled anyway, it says the direction is unclear', () async {
    final o = held(
      'direction unclear',
      direction: null,
      checked: true,
      parser: genericParserId,
      at: DateTime(2026, 12, 15, 9),
    );
    await store.record(message('sms:27', o), o);
    final source = LedgerMoneySource(_Api(), now: () => now, ledger: store);
    var item = (await source.load()).review.firstWhere((r) => r.id == 'sms:27');
    expect((item.title, item.amountMinor, item.canPost), ('Direction unclear', 30000, false));
    expect(item.candidates, isEmpty);
    // An older build could still send It's a payment: nothing posts, and the
    // reason is the direction, not the amount.
    await source.settle('sms:27', const Settlement.payment());
    item = (await source.load()).review.firstWhere((r) => r.id == 'sms:27');
    expect((item.title, item.decided, item.canPost), ('Direction unclear', true, false));
    expect(item.detail, contains('paid or received'));
    expect(item.detail, isNot(contains('no amount checked')));
  });

  testWidgets("a direction-less checked hold: amount shown, It's a payment not offered", (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    const item = ReviewItem(
      id: 'sms:27',
      kind: ReviewKind.check,
      title: 'Direction unclear',
      detail: 'Held shop. Paid or received? The message does not say clearly.',
      amountMinor: 30000,
      canPost: false,
    );
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: ReviewPage(items: const [item], actions: _NoActions()),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('₹300.00'), findsOneWidget);
    expect(find.text("It's a payment"), findsNothing);
    expect(find.text('Not a payment'), findsOneWidget);
  });

  testWidgets('Review card: Show message opens the text; waiting items are apart and settleable', (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    const items = [
      ReviewItem(
        id: 'sms:21',
        kind: ReviewKind.check,
        title: 'The model and the text disagree',
        detail: 'd',
        amountMinor: 30000,
      ),
      ReviewItem(id: 'sms:23', kind: ReviewKind.waiting, title: 'Several amounts', detail: 'd'),
      ReviewItem(id: 'sms:25', kind: ReviewKind.held, title: 'Maybe not completed', detail: 'd'),
      // Listed, not counted (until format items come from real data).
      ReviewItem(kind: ReviewKind.format, title: 'Confirm a format', detail: 'd'),
    ];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: ReviewPage(items: items, actions: _NoActions(), messages: _Messages()),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('1 to check · about 10 s in all'), findsOneWidget);
    expect(find.text('Waiting for the model'), findsOneWidget);
    expect(find.text('Confirm a format'), findsOneWidget);
    expect(find.text('Held back, no action needed'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Maybe not completed'), 200, scrollable: find.byType(Scrollable).first);
    final heldCard = find.ancestor(of: find.text('Maybe not completed'), matching: find.byType(Surface)).first;
    await t.ensureVisible(heldCard);
    await t.pumpAndSettle();
    expect(find.descendant(of: heldCard, matching: find.text('Show message')), findsOneWidget);
    expect(find.descendant(of: heldCard, matching: find.text('Not a payment')), findsOneWidget);
    expect(find.descendant(of: heldCard, matching: find.text("It's a payment")), findsNothing);
    expect(find.text('Not a payment'), findsNWidgets(3));
    expect(find.text("It's a payment"), findsOneWidget, reason: 'only the checked amount can post');
    await t.tap(find.descendant(of: heldCard, matching: find.text('Show message')));
    await t.pumpAndSettle();
    expect(find.descendant(of: find.byType(MessageTile), matching: find.text('Synthetic held text')), findsOneWidget);
  });
}

class _Messages implements MessageReader {
  @override
  Future<LinkedMessage?> message(String messageId) async => LinkedMessage(
    at: DateTime(2026, 12, 14, 11),
    sender: 'XX-TESTBK',
    kind: MessageKind.sms,
    reader: TxnSource.ai,
    body: 'Synthetic held text',
  );
}

class _NoActions implements ReviewActions {
  @override
  Future<void> settle(String messageId, Settlement settlement) async {}
  @override
  Future<void> undo(String messageId) async {}
}
