// All messages and observations in this file are synthetic test data, not real messages.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/capture/capture_api.dart';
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
}

/// Two SMS payments of ₹300 ten minutes apart and an email between them
/// that matches both (in review); a same-reference conflict (in review, its
/// candidate has another amount).
Future<LedgerStore> reviewLedger() async {
  final store = LedgerStore.open(NativeDatabase.memory());
  Future<void> rec(String id, Observation o) => store.record(message(id, o), o);
  await rec('sms:1', reading(amount: 30000, at: DateTime(2026, 12, 14, 10), payee: 'Uber'));
  await rec('sms:2', reading(amount: 30000, at: DateTime(2026, 12, 14, 10, 10), payee: 'Ola'));
  final mail = reading(amount: 30000, at: DateTime(2026, 12, 14, 10, 5), payee: 'Ride receipt', parser: 'ai:g');
  await store.record(
    SourceMessage(
      id: 'email:1',
      source: MessageSource.email,
      sender: 'receipts@test',
      senderKey: 'receipts@test',
      institutionId: 'hdfc',
      sentAt: mail.occurredAt!,
      receivedAt: mail.occurredAt!,
      body: 'synthetic',
    ),
    mail,
  );
  await rec('sms:3', reading(amount: 100, at: DateTime(2026, 12, 10, 9), payee: 'Cafe', reference: 'R9'));
  await rec('sms:4', reading(amount: 200, at: DateTime(2026, 12, 10, 10), payee: 'Cafe', reference: 'R9'));
  return store;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  late LedgerMoneySource source;
  late int told;
  late MemoryJobScheduler jobs;
  setUp(() async {
    store = await reviewLedger();
    jobs = MemoryJobScheduler();
    source = LedgerMoneySource(_Api(), now: () => now, ledger: store, jobs: jobs);
    told = 0;
    source.addListener(() => told++);
  });
  tearDown(() => store.close());

  Future<String> txnOf(String payee) async =>
      (await store.postedBetween()).firstWhere((p) => p.txn.counterparty == payee).txn.id;

  test('review items carry the payments they may be the same as (same amount only)', () async {
    final s = await source.load();
    expect(s.review.map((r) => r.id), ['email:1', 'sms:4']);
    final email = s.review.first;
    expect(email.title, 'Possible duplicate');
    expect(email.amountMinor, 30000);
    expect(
      [for (final c in email.candidates) (c.title, c.amountMinor, c.at, c.account)],
      [
        ('Uber', 30000, DateTime(2026, 12, 14, 10), 'HDFC Bank ••1234'),
        ('Ola', 30000, DateTime(2026, 12, 14, 10, 10), 'HDFC Bank ••1234'),
      ],
    );
    // The conflict's recorded payment has another amount: "Same" cannot apply.
    expect(s.review.last.candidates, isEmpty);
    expect(s.settled, isEmpty);
  });

  test("It's a payment: posted once, decided by you in its sheet, undo voids it and asks again", () async {
    await source.settle('sms:4', const Settlement.payment());
    expect(told, 1, reason: 'the screens reload');
    expect(jobs.chained, [JobKind.insights], reason: 'saved figures (the widget) follow');
    var s = await source.load();
    expect(s.review.map((r) => r.id), ['email:1']);
    final cafe = s.txns.where((t) => t.title == 'Cafe').map((t) => t.amountMinor).toList();
    expect(cafe, unorderedEquals([100, 200]));
    expect(s.spentMinor, 30000 * 2 + 100 + 200);
    final id = (await store.observation('sms:4'))!.txnId!;
    final d = await source.detail(id);
    expect([for (final x in d.decisions) (x.messageId, x.kind)], [('sms:4', SettleKind.payment)]);

    await source.undo('sms:4');
    expect(told, 2);
    expect(jobs.chained, [JobKind.insights, JobKind.insights]);
    s = await source.load();
    expect(s.review.map((r) => r.id), ['email:1', 'sms:4']);
    expect(s.spentMinor, 30000 * 2 + 100);
    expect((await store.txn(id))!.state, TxnState.void_, reason: 'voided, never deleted');
    expect((await source.detail(id)).decisions, isEmpty);
  });

  test('Same as: one payment, one transaction; a re-read keeps it; undo detaches', () async {
    final uber = await txnOf('Uber');
    await source.settle('email:1', Settlement.sameAs(uber));
    var s = await source.load();
    expect(s.review.map((r) => r.id), ['sms:4']);
    expect(s.txns.where((t) => t.amountMinor == 30000), hasLength(2), reason: 'no third transaction');
    expect([for (final x in (await source.detail(uber)).decisions) x.kind], [SettleKind.sameAs]);

    // The model reads the email again (as the read job or reconcile-all
    // would record it): the decision stands.
    final again = reading(amount: 30000, at: DateTime(2026, 12, 14, 10, 5), payee: 'Ride receipt', parser: 'ai:h');
    final m = SourceMessage(
      id: 'email:1',
      source: MessageSource.email,
      sender: 'receipts@test',
      senderKey: 'receipts@test',
      institutionId: 'hdfc',
      sentAt: again.occurredAt!,
      receivedAt: again.occurredAt!,
      body: 'synthetic',
    );
    expect(await store.record(m, again), KeepAndRefresh(uber));
    s = await source.load();
    expect(s.review.map((r) => r.id), ['sms:4']);

    await source.undo('email:1');
    s = await source.load();
    expect(s.review.map((r) => r.id), ['email:1', 'sms:4']);
    expect((await store.evidenceOf(uber)).map((e) => e.messageId), ['sms:1']);
  });

  test('a disputed re-read under a decision: nothing posted, back in review with Undo, no amount offered', () async {
    await source.settle('sms:4', const Settlement.payment());
    expect((await source.load()).review.single.decided, isFalse, reason: 'the other item has no decision');
    // The model reads sms:4 again with an amount the text does not have.
    final disputed = Observation(
      status: ObservationStatus.needsReview,
      parser: 'ai:g',
      amountMinor: 990000,
      direction: Direction.debit,
      accountLast4: '1234',
      reference: 'R9',
      counterparty: 'Cafe',
      reason: 'model amount disagrees with text',
      occurredAt: DateTime(2026, 12, 10, 10),
      institutionId: 'hdfc',
      source: MessageSource.sms,
    );
    await store.record(message('sms:4', disputed), disputed);
    final s = await source.load();
    expect(s.txns.map((t) => t.amountMinor), isNot(contains(990000)));
    expect(s.spentMinor, 30000 * 2 + 100);
    final back = s.review.firstWhere((r) => r.id == 'sms:4');
    expect(back.decided, isTrue);
    expect(back.title, 'Amount not confirmed');
    expect(back.amountMinor, isNull, reason: "It's a payment is not offered");
  });

  test('Not a payment: listed as settled, never posted; undo brings it back', () async {
    await source.settle('sms:4', const Settlement.notPayment());
    var s = await source.load();
    expect(s.review.map((r) => r.id), ['email:1']);
    expect([for (final i in s.settled) (i.id, i.title, i.amountMinor)], [('sms:4', 'Cafe', 200)]);
    expect(s.spentMinor, 30000 * 2 + 100);
    // Tracked only.
    final later = LedgerMoneySource(
      _Api()..kv[Prefs.trackFrom.key] = Prefs.trackFrom.encode(DateTime(2026, 12, 11))!,
      now: () => now,
      ledger: store,
    );
    expect((await later.load()).settled, isEmpty);

    await source.undo('sms:4');
    s = await source.load();
    expect(s.settled, isEmpty);
    expect(s.review.map((r) => r.id), ['email:1', 'sms:4']);
  });

  test('a failed write throws and does not tell the screens to reload', () async {
    final closed = LedgerMoneySource(_NoLedgerApi(), now: () => now);
    var n = 0;
    closed.addListener(() => n++);
    await expectLater(closed.settle('sms:4', const Settlement.notPayment()), throwsA(anything));
    expect(n, 0);
  });
}

/// A capture build whose ledger cannot be opened.
class _NoLedgerApi extends _Api {
  @override
  Future<LedgerTarget> ledgerTarget() => throw MissingPluginException();
}
