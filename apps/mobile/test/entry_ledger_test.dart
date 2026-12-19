// All messages, readings, payees and notes in this file are synthetic test data.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/category_actions.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/entry_actions.dart';
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/txn_detail.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/capture_kv.dart' show prefsOf;
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:money_storage/money_storage.dart';

import 'ledger_snapshot_test.dart' show message, now, reading;

class _Api extends CaptureApi {
  final kv = <String, String>{Prefs.trackFrom.key: Prefs.trackFrom.encode(DateTime(2026, 12))!};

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

  @override
  Future<void> aiDelete(String key) async => kv.remove(key);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  late LedgerMoneySource source;
  late int told;
  late MemoryJobScheduler jobs;

  Future<void> rec(String id, Observation o) => store.record(message(id, o), o);

  setUp(() async {
    store = LedgerStore.open(NativeDatabase.memory());
    await rec('sms:1', reading(amount: 64800, at: DateTime(2026, 12, 14, 20), payee: 'Swiggy'));
    await rec('sms:2', reading(amount: 50000, at: DateTime(2026, 12, 12, 9), payee: 'Swiggy'));
    jobs = MemoryJobScheduler();
    source = LedgerMoneySource(_Api(), now: () => now, ledger: store, jobs: jobs);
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
    // The entry's note is the payment's (F5).
    expect(t.note, 'Two teas');
    expect(t.entry!.id, saved.entryId);
    expect(s.spentMinor, before.spentMinor + 4000);
    final detail = await source.detail(t.id!);
    expect(detail.messages.single.kind, MessageKind.manual);
    // Shown once, as the payment's note: not again as the entry's text.
    expect(detail.messages.single.body, isNull);

    await source.editEntry(saved.entryId, cash(6000, payee: 'Tea corner'));
    final edited = (await source.load()).txns.firstWhere((x) => x.id == t.id);
    expect(edited.title, 'Tea corner');
    expect(edited.amountMinor, 6000);
    expect(edited.note, isNull);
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
    final payee = swiggy.first.payeeRef!;
    expect((payee.credit, payee.key), (false, 'swiggy'));
    await source.chooseCategory(payee, Category.groceries);
    await source.addEntry(cash(30000, payee: 'Swiggy', at: DateTime(2026, 12, 13, 9)));
    s = await source.load();
    final all = s.txns.where((t) => t.title == 'Swiggy').toList();
    expect(all, hasLength(3));
    expect(all.map((t) => t.category).toSet(), {Category.groceries});
    expect(all.every((t) => t.categoryChosen), isTrue);
    expect(s.spendByCategory[Category.groceries], 64800 + 50000 + 30000);
    expect(s.payees.of(payee).category, Category.groceries);
    expect(s.payees.of(payee).count, 3);
    await source.chooseCategory(payee, null);
    s = await source.load();
    expect(s.txns.where((t) => t.title == 'Swiggy').map((t) => t.category).toSet(), {Category.food});
  });

  test('a name given to a payee shows on all its payments, keeps its key, and can be forgotten', () async {
    var s = await source.load();
    final payee = s.txns.firstWhere((t) => t.title == 'Swiggy').payeeRef!;
    await source.rename(payee, 'Late dinners');
    s = await source.load();
    final named = s.txns.where((t) => t.payeeRef == payee).toList();
    expect(named, hasLength(2));
    expect(named.map((t) => t.title).toSet(), {'Late dinners'});
    expect(named.every((t) => t.named), isTrue);
    expect(s.txns.where((t) => t.title == 'Swiggy'), isEmpty);
    await source.rename(payee, null);
    s = await source.load();
    expect(s.txns.where((t) => t.title == 'Swiggy'), hasLength(2));
  });

  test("Gifts on one payment stays on it: the payee's other payments and next suggestion keep theirs", () async {
    var s = await source.load();
    final swiggy = s.txns.where((t) => t.title == 'Swiggy').toList()..sort((a, b) => b.at.compareTo(a.at));
    await source.choosePaymentCategory(swiggy.first.id!, Category.gifts);
    s = await source.load();
    final after = {for (final t in s.txns.where((t) => t.title == 'Swiggy')) t.id: t.category};
    expect(after[swiggy.first.id], Category.gifts);
    expect(after[swiggy.last.id], Category.food);
    expect(s.payees.of(swiggy.first.payeeRef!).lastCategory, isNull, reason: 'a gift is not their usual');
    expect(s.spendByCategory[Category.gifts], swiggy.first.amountMinor);
  });

  test("an own category: the load sets it up itself (a fresh worker), and removing it puts back the app's pick", () async {
    final api = _Api();
    final own = LedgerMoneySource(api, now: () => now, ledger: store, jobs: jobs);
    final actions = CategoryActions(prefs: prefsOf(api), forgetting: own, now: () => now);
    addTearDown(Category.use);
    final pets = await actions.add('Pets', icon: 2);
    var s = await own.load();
    final swiggy = s.txns.where((t) => t.title == 'Swiggy').toList();
    await own.choosePaymentCategory(swiggy.first.id!, pets);
    await own.chooseCategory(swiggy.first.payeeRef!, pets);

    // A worker starts with the built-ins only: the load reads the rest.
    Category.use();
    s = await own.load();
    final shown = s.txns.where((t) => t.title == 'Swiggy').toList();
    expect(shown.map((t) => t.category.label).toSet(), {'Pets'});
    expect(shown.every((t) => t.categoryChosen), isTrue);
    expect(s.spendByCategory[pets], 64800 + 50000);

    final undo = await actions.remove(pets);
    s = await own.load();
    expect(s.txns.where((t) => t.title == 'Swiggy').map((t) => (t.category, t.categoryChosen)).toSet(), {
      (Category.food, false),
    });
    await undo();
    s = await own.load();
    expect(s.txns.where((t) => t.title == 'Swiggy').map((t) => t.category.label).toSet(), {'Pets'});
  });

  test('a category picked while entering is remembered for the payee, or the payment without one', () async {
    await source.addEntry(cash(1000, payee: 'Corner Store', category: Category.groceries));
    await source.addEntry(cash(2000, category: Category.bills));
    final s = await source.load();
    expect(s.txns.firstWhere((t) => t.title == 'Corner Store').category, Category.groceries);
    final unnamed = s.txns.firstWhere((t) => t.amountMinor == 2000);
    expect(unnamed.category, Category.bills);
    expect(unnamed.payeeRef, isNull);
    expect((await store.categoryChoices())[unnamed.entry!.id], 'bills', reason: 'kept by the entry');
    expect((await store.payeeProfile(const PayeeKey(Direction.debit, 'corner store')))!.category, 'groceries');
  });

  test('a payee renamed on screen keeps its category (found by its raw counterparty); a new choice follows', () async {
    final o = reading(amount: 9900, at: DateTime(2026, 12, 10, 12), payee: 'acmefoods.4471@okbank');
    await rec('sms:7', o);
    var s = await source.load();
    final before = s.txns.firstWhere((t) => t.amountMinor == 9900);
    await source.chooseCategory(before.payeeRef!, Category.shopping);
    // The model names it differently on a re-read: another display name.
    final renamed = Observation.fromJson({...o.toJson(), 'merchantSuggestion': 'Acme Foods'});
    await rec('sms:7', renamed);
    s = await source.load();
    final after = s.txns.firstWhere((t) => t.amountMinor == 9900);
    expect(after.title, 'Acme Foods');
    expect(after.payeeRef, isNot(before.payeeRef));
    expect((after.category, after.categoryChosen), (Category.shopping, true));
    expect(s.payees.of(after.payeeRef!).category, Category.shopping);
    await source.chooseCategory(after.payeeRef!, Category.food);
    s = await source.load();
    expect(s.txns.firstWhere((t) => t.amountMinor == 9900).category, Category.food);
  });

  test('a choice moved from schema 4 (no raw key) survives a model rename after one load', () async {
    final o = reading(amount: 9900, at: DateTime(2026, 12, 10, 12), payee: 'acmefoods.4471@okbank');
    await rec('sms:7', o);
    var s = await source.load();
    final ref = s.txns.firstWhere((t) => t.amountMinor == 9900).payeeRef!;
    // As the 4 → 5 step leaves it: under the name, no raw key.
    await store.setPayeeCategory(PayeeKey(Direction.debit, ref.key), 'shopping');
    s = await source.load(); // notes the raw key, once
    expect((await store.payeeProfile(PayeeKey(Direction.debit, ref.key)))!.rawKeys, {ref.raw});
    await rec('sms:7', Observation.fromJson({...o.toJson(), 'merchantSuggestion': 'Acme Foods'}));
    s = await source.load();
    final t = s.txns.firstWhere((t) => t.amountMinor == 9900);
    expect(t.title, 'Acme Foods');
    expect((t.category, t.categoryChosen), (Category.shopping, true));
  });

  test("an entry made without a payee, then given one with a category: the payee's shows", () async {
    final saved = await source.addEntry(cash(2000, category: Category.bills));
    expect((await source.load()).txns.firstWhere((t) => t.amountMinor == 2000).category, Category.bills);
    await source.editEntry(saved.entryId, cash(2000, payee: 'Corner Store', category: Category.groceries));
    final t = (await source.load()).txns.firstWhere((t) => t.amountMinor == 2000);
    expect((t.title, t.category, t.categoryChosen), ('Corner Store', Category.groceries, true));
  });

  test("a payee choice made on a payment replaces that payment's own; Undo puts both back", () async {
    var s = await source.load();
    final swiggy = s.txns.firstWhere((t) => t.title == 'Swiggy');
    await source.choosePaymentCategory(swiggy.id!, Category.bills);
    s = await source.load();
    expect(s.txns.firstWhere((t) => t.id == swiggy.id).category, Category.bills);
    final undo = await source.chooseCategory(swiggy.payeeRef!, Category.groceries, on: swiggy);
    s = await source.load();
    expect(s.txns.where((t) => t.title == 'Swiggy').map((t) => t.category).toSet(), {Category.groceries});
    await undo();
    s = await source.load();
    expect(s.txns.firstWhere((t) => t.id == swiggy.id).category, Category.bills);
    expect(s.txns.firstWhere((t) => t.title == 'Swiggy' && t.id != swiggy.id).category, Category.food);
  });

  test('a payee category is kept per direction: a refund from Swiggy is not Swiggy spend', () async {
    await rec(
      'sms:9',
      reading(amount: 20000, at: DateTime(2026, 12, 14, 21), payee: 'Swiggy', direction: Direction.credit),
    );
    var s = await source.load();
    final refund = s.txns.firstWhere((t) => t.credit && t.title == 'Swiggy');
    expect((refund.payeeRef!.credit, refund.payeeRef!.key), (true, 'swiggy'));
    await source.chooseCategory(refund.payeeRef!, Category.transfers);
    s = await source.load();
    expect(s.txns.where((t) => !t.credit && t.title == 'Swiggy').map((t) => t.category).toSet(), {Category.food});
    expect(s.txns.firstWhere((t) => t.credit && t.title == 'Swiggy').category, Category.transfers);
    expect(s.spendByCategory[Category.food], 64800 + 50000);
  });

  test('an entry with no account and an SMS like it: asked on Review, "Not the same" keeps two', () async {
    await source.addEntry(cash(12300, payee: 'Bakery').withAccount(null));
    await rec('sms:3', reading(amount: 12300, at: DateTime(2026, 12, 15, 11), payee: 'bakery@upi'));
    var s = await source.load();
    final item = s.review.single;
    expect(item.title, 'Is this the payment you added by hand?');
    expect(item.maybeByHand, isTrue);
    expect(item.candidates, hasLength(1));
    await source.settle(item.id!, const Settlement.payment());
    s = await source.load();
    expect(s.review, isEmpty);
    expect(s.txns.where((t) => t.amountMinor == 12300), hasLength(2));
  });

  test('"Not the same payment" on a merged payment keeps two, and Undo merges them again', () async {
    final card = (await source.load()).accounts.firstWhere((a) => a.id != cashAccountId).id;
    await source.addEntry(
      EntryInput(amountMinor: 12300, credit: false, at: DateTime(2026, 12, 15, 10), payee: 'Bakery', accountId: card),
    );
    await rec('sms:3', reading(amount: 12300, at: DateTime(2026, 12, 15, 10, 2), payee: 'bakery@upi'));
    var merged = (await source.load()).txns.where((t) => t.amountMinor == 12300).single;
    expect(merged.merged, isTrue);
    await source.notSamePayment(merged.entry!.id);
    var s = await source.load();
    final two = s.txns.where((t) => t.amountMinor == 12300).toList();
    expect(two, hasLength(2));
    expect(two.where((t) => t.byHand), hasLength(1));
    expect(two.any((t) => t.merged), isFalse);
    // A re-read of the SMS keeps them apart.
    await rec('sms:3', reading(amount: 12300, at: DateTime(2026, 12, 15, 10, 2), payee: 'bakery@upi'));
    expect((await source.load()).txns.where((t) => t.amountMinor == 12300), hasLength(2));
    await source.samePayment(merged.entry!.id, merged.id!);
    s = await source.load();
    merged = s.txns.where((t) => t.amountMinor == 12300).single;
    expect(merged.merged, isTrue);
  });

  test('a category picked for an entry with no payee survives review', () async {
    await rec('sms:3', reading(amount: 2000, at: DateTime(2026, 12, 15, 9, 5)));
    final saved = await source.addEntry(cash(2000, category: Category.bills).withAccount(null));
    expect(saved.inReview, isTrue);
    final item = (await source.load()).review.single;
    await source.settle(item.id!, Settlement.sameAs(item.candidates.single.txnId));
    final t = (await source.load()).txns.where((t) => t.amountMinor == 2000).single;
    expect(t.category, Category.bills);
  });

  test('every hand-entry write chains the insights job (the widget follows a quick add)', () async {
    final card = (await source.load()).accounts.firstWhere((a) => a.id != cashAccountId).id;
    final saved = await source.addEntry(
      EntryInput(amountMinor: 12300, credit: false, at: DateTime(2026, 12, 15, 10), payee: 'Bakery', accountId: card),
    );
    expect(jobs.chained, [JobKind.insights]);
    await source.editEntry(
      saved.entryId,
      EntryInput(amountMinor: 12300, credit: false, at: DateTime(2026, 12, 15, 10), payee: 'Bakery', accountId: card),
    );
    expect(jobs.chained, hasLength(2));
    await rec('sms:3', reading(amount: 12300, at: DateTime(2026, 12, 15, 10, 2), payee: 'bakery@upi'));
    final merged = (await source.load()).txns.where((t) => t.amountMinor == 12300).single;
    await source.notSamePayment(saved.entryId);
    await source.samePayment(saved.entryId, merged.id!);
    await source.deleteEntry(saved.entryId);
    await source.restoreEntry(saved.entryId);
    expect(jobs.chained, List.filled(6, JobKind.insights));
  });

  test("smart defaults: the last entry's account is remembered (Prefs); a payee's last account comes from its payments", () async {
    var s = await source.load();
    expect(s.lastEntryAccount, isNull);
    final card = s.accounts.firstWhere((a) => a.id != cashAccountId);
    // Swiggy was paid from the card (its SMS name the account).
    final swiggy = s.payees.of(PayeeRef.entered('Swiggy', credit: false)!);
    expect(swiggy.lastAccountIn(s.accounts), card.id);
    expect(entryAccount(s.accounts, payee: swiggy, lastUsed: cashAccountId), card.id);

    final saved = await source.addEntry(cash(4000, payee: 'Chai stall'));
    s = await source.load();
    expect(s.lastEntryAccount, cashAccountId);
    expect(entryAccount(s.accounts, payee: s.payees.of(PayeeRef.entered('Chai stall', credit: false)!)), cashAccountId);
    // An edit is not a new use.
    await source.editEntry(saved.entryId, cash(4000, payee: 'Chai stall').withAccount(card.id));
    expect((await source.load()).lastEntryAccount, cashAccountId);
    await source.addEntry(cash(500, payee: 'Bakery').withAccount(card.id));
    expect((await source.load()).lastEntryAccount, card.id);
    // Unchanged: not written again (a Prefs write tells every listener).
    var told = 0;
    prefsOf(source.api).addListener(() => told++);
    await source.addEntry(cash(600, payee: 'Bakery').withAccount(card.id));
    expect(told, 0);
    await source.addEntry(cash(700, payee: 'Bakery'));
    expect(told, 1);
  });

  test('an edit that now looks like a recorded payment says so', () async {
    final saved = await source.addEntry(cash(1000, payee: 'Tea'));
    final edited = await source.editEntry(
      saved.entryId,
      EntryInput(amountMinor: 50000, credit: false, at: DateTime(2026, 12, 12, 9, 30), payee: 'Tea'),
    );
    expect(edited.looksRecorded, isTrue);
  });
}

extension on EntryInput {
  EntryInput withAccount(String? accountId) => EntryInput(
    amountMinor: amountMinor,
    credit: credit,
    at: at,
    payee: payee,
    accountId: accountId,
    note: note,
    category: category,
  );
}
