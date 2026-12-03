// All messages, readings, payees and notes in this file are synthetic test data.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/entry_actions.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/txn_detail.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_app/capture/track_from.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:money_storage/money_storage.dart';

import 'ledger_snapshot_test.dart' show message, now, reading;

class _Api extends CaptureApi {
  final kv = <String, String>{trackFromKey: trackFromJson(DateTime(2026, 12))};

  @override
  Future<List<QueuedMessage>> messages(List<int> ids) async => const [];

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

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  late LedgerMoneySource source;
  late int told;

  Future<void> rec(String id, Observation o) => store.record(message(id, o), o);

  setUp(() async {
    store = LedgerStore.open(NativeDatabase.memory());
    await rec('sms:1', reading(amount: 64800, at: DateTime(2026, 12, 14, 20), payee: 'Swiggy'));
    await rec('sms:2', reading(amount: 50000, at: DateTime(2026, 12, 12, 9), payee: 'Swiggy'));
    source = LedgerMoneySource(_Api(), now: () => now, ledger: store);
    told = 0;
    source.addListener(() => told++);
  });
  tearDown(() => store.close());

  EntryInput cash(int minor, {String? payee, DateTime? at, Category? category, String? note}) => EntryInput(
    amountMinor: minor,
    credit: false,
    at: at ?? DateTime(2026, 12, 15, 9),
    payee: payee,
    accountId: cashAccountId,
    note: note,
    category: category,
  );

  test('a cash payment entered by hand: listed, counted, editable, with its note', () async {
    final before = await source.load();
    expect(before.accounts.first.label, 'Cash');
    expect(before.accounts.map((a) => a.label), contains('HDFC Bank ••1234'));
    final saved = await source.addEntry(cash(4000, payee: 'Chai stall', note: 'Two teas'));
    expect(saved.inReview, isFalse);
    expect(told, 1);
    final s = await source.load();
    final t = s.txns.firstWhere((t) => t.title == 'Chai stall');
    expect(t.byHand, isTrue);
    expect(t.source, TxnSource.manual);
    expect(t.account, 'Cash');
    expect(t.entry!.note, 'Two teas');
    expect(t.entry!.id, saved.entryId);
    expect(s.spentMinor, before.spentMinor + 4000);
    final detail = await source.detail(t.id!);
    expect(detail.messages.single.kind, MessageKind.manual);
    expect(detail.messages.single.body, 'Two teas');

    await source.editEntry(saved.entryId, cash(6000, payee: 'Tea corner'));
    final edited = (await source.load()).txns.firstWhere((x) => x.id == t.id);
    expect(edited.title, 'Tea corner');
    expect(edited.amountMinor, 6000);
    expect(edited.entry!.note, isNull);
  });

  test('delete removes it from the numbers; Undo brings it back', () async {
    final base = (await source.load()).spentMinor;
    final saved = await source.addEntry(cash(4000, payee: 'Chai stall'));
    await source.deleteEntry(saved.entryId);
    var s = await source.load();
    expect(s.spentMinor, base);
    expect(s.txns.where((t) => t.title == 'Chai stall'), isEmpty);
    await source.restoreEntry(saved.entryId);
    s = await source.load();
    expect(s.spentMinor, base + 4000);
    expect(s.txns.where((t) => t.title == 'Chai stall'), hasLength(1));
  });

  test('the SMS first: the entry waits on Review with "Same as"; settled, counted once', () async {
    final base = (await source.load()).spentMinor;
    final saved = await source.addEntry(
      EntryInput(amountMinor: 64800, credit: false, at: DateTime(2026, 12, 14, 21), payee: 'Swiggy'),
    );
    expect(saved.inReview, isTrue);
    var s = await source.load();
    expect(s.spentMinor, base);
    final item = s.review.single;
    expect(item.id, saved.entryId);
    expect(item.byHand, isTrue);
    expect(item.title, 'Already recorded?');
    expect(item.candidates.single.amountMinor, 64800);
    await source.settle(item.id!, Settlement.sameAs(item.candidates.single.txnId));
    s = await source.load();
    expect(s.review, isEmpty);
    expect(s.spentMinor, base);
    final t = s.txns.firstWhere((t) => t.id == item.candidates.single.txnId);
    expect(t.byHand, isFalse, reason: 'a message backs it: not deletable');
    expect(t.entry, isNotNull);
  });

  test('entered first with the card, then the SMS: one payment', () async {
    final card = (await source.load()).accounts.firstWhere((a) => a.id != cashAccountId).id;
    await source.addEntry(
      EntryInput(amountMinor: 12300, credit: false, at: DateTime(2026, 12, 15, 10), payee: 'Bakery', accountId: card),
    );
    await rec('sms:3', reading(amount: 12300, at: DateTime(2026, 12, 15, 10, 2), payee: 'bakery@upi'));
    final s = await source.load();
    final t = s.txns.where((t) => t.amountMinor == 12300).single;
    expect(t.title, 'Bakery', reason: 'what the user typed');
    expect(t.source, TxnSource.rule);
    expect(t.byHand, isFalse);
  });

  test('a category chosen for a payee applies to all its payments, new ones too; null forgets it', () async {
    var s = await source.load();
    final swiggy = s.txns.where((t) => t.title == 'Swiggy').toList();
    expect(swiggy, hasLength(2));
    expect(swiggy.first.category, Category.food);
    expect(swiggy.first.categoryKey, 'payee:swiggy');
    await source.chooseCategory('payee:swiggy', Category.groceries);
    await source.addEntry(cash(30000, payee: 'Swiggy', at: DateTime(2026, 12, 13, 9)));
    s = await source.load();
    final all = s.txns.where((t) => t.title == 'Swiggy').toList();
    expect(all, hasLength(3));
    expect(all.map((t) => t.category).toSet(), {Category.groceries});
    expect(all.every((t) => t.categoryChosen), isTrue);
    expect(s.spendByCategory[Category.groceries], 64800 + 50000 + 30000);
    await source.chooseCategory('payee:swiggy', null);
    s = await source.load();
    expect(s.txns.where((t) => t.title == 'Swiggy').map((t) => t.category).toSet(), {Category.food});
  });

  test('a category picked while entering is remembered for the payee, or the payment without one', () async {
    await source.addEntry(cash(1000, payee: 'Corner Store', category: Category.groceries));
    await source.addEntry(cash(2000, category: Category.bills));
    final s = await source.load();
    expect(s.txns.firstWhere((t) => t.title == 'Corner Store').category, Category.groceries);
    final unnamed = s.txns.firstWhere((t) => t.amountMinor == 2000);
    expect(unnamed.category, Category.bills);
    expect(unnamed.categoryKey, 'txn:${unnamed.id}');
    expect((await store.categoryChoices())['payee:corner store'], 'groceries');
  });
}
